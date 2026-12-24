import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'cast_event.dart';
import 'dlna_models.dart';

part 'dlna_cast_engine.g.dart';

/// UPnP `AVTransport` SOAP cast session engine for cross-platform DLNA
/// MediaRenderers.
///
/// Drives `SetAVTransportURI`, `Play`, `Pause`, `Seek`, and `Stop`, polls
/// `GetPositionInfo` + `GetTransportInfo` periodically, retries an ignored
/// pre-playing initial `Seek` once upon entering `PLAYING`, and emits unified
/// [CastEvent]s matching the AirPlay lifecycle contract.
class DlnaCastEngine {
  DlnaCastEngine({
    Dio? dio,
    Duration pollInterval = const Duration(seconds: 1),
    DateTime Function() now = DateTime.now,
  }) : _dio = dio ?? createDirectLanDio(),
       _ownsDio = dio == null,
       _pollInterval = pollInterval,
       _now = now;

  static const Duration _externalStopGraceWindow = Duration(seconds: 5);
  static const int _initialSeekThresholdMs = 2000;
  static const int _maxConsecutivePollFailures = 3;

  final Dio _dio;
  final bool _ownsDio;
  final Duration _pollInterval;
  final DateTime Function() _now;
  final StreamController<CastEvent> _eventController =
      StreamController<CastEvent>.broadcast();

  DlnaDevice? _activeDevice;
  Timer? _pollTimer;
  int _sessionGen = 0;
  int? _inFlightPollGen;
  int _consecutivePollFailures = 0;
  int? _pendingInitialSeekMs;
  int _lastKnownPositionMs = 0;
  int _lastDurationMs = 0;
  bool _lastIsPlaying = false;
  bool _hasObservedPlaying = false;
  DateTime _sessionStartedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  /// Broadcast stream of DLNA cast lifecycle and progress events.
  Stream<CastEvent> get events => _eventController.stream;

  /// Currently active DLNA renderer, or `null` when idle.
  DlnaDevice? get activeDevice => _activeDevice;

  /// Starts casting [url] on [device], optionally seeking to [positionMs].
  Future<void> startCast({
    required DlnaDevice device,
    required String url,
    String title = '',
    int positionMs = 0,
  }) async {
    if (_disposed) return;
    final gen = ++_sessionGen;
    _pollTimer?.cancel();
    _pollTimer = null;

    final previousDevice = _activeDevice;
    _consecutivePollFailures = 0;
    _pendingInitialSeekMs = null;
    _lastKnownPositionMs = positionMs > 0 ? positionMs : 0;
    _lastDurationMs = 0;
    _lastIsPlaying = true;
    _hasObservedPlaying = false;

    if (previousDevice != null && previousDevice != device) {
      unawaited(
        _postSoapAction(
          previousDevice,
          'Stop',
          DlnaXmlCodec.buildStopBody(serviceType: previousDevice.serviceType),
        ).catchError((_) => ''),
      );
    }

    try {
      await _postSoapAction(
        device,
        'Stop',
        DlnaXmlCodec.buildStopBody(serviceType: device.serviceType),
      );
    } catch (_) {
      // Best-effort pre-Stop; many renderers return SOAP 500/701 when idle.
    }
    if (_disposed || gen != _sessionGen) return;

    try {
      try {
        await _postSoapAction(
          device,
          'SetAVTransportURI',
          DlnaXmlCodec.buildSetAvTransportUriBody(
            serviceType: device.serviceType,
            url: url,
            title: title,
          ),
        );
      } on DioException catch (e) {
        if (_disposed || gen != _sessionGen) return;
        final statusCode = e.response?.statusCode ?? 0;
        final isSoapFaultOrBadResponse =
            e.type == DioExceptionType.badResponse || statusCode >= 400;
        if (!isSoapFaultOrBadResponse) rethrow;
        await _postSoapAction(
          device,
          'SetAVTransportURI',
          DlnaXmlCodec.buildSetAvTransportUriBody(
            serviceType: device.serviceType,
            url: url,
            title: title,
            includeMetadata: false,
          ),
        );
      }
      if (_disposed || gen != _sessionGen) return;

      await _postSoapAction(
        device,
        'Play',
        DlnaXmlCodec.buildPlayBody(serviceType: device.serviceType),
      );
    } catch (error) {
      if (!_disposed && gen == _sessionGen) {
        _activeDevice = null;
        _lastIsPlaying = false;
        _emit(
          CastEvent(type: CastEventType.failed, reason: 'DLNA 投屏启动失败：$error'),
        );
      }
      rethrow;
    }

    if (_disposed || gen != _sessionGen) return;

    _activeDevice = device;
    _sessionStartedAt = _now();

    if (previousDevice != device) {
      _emit(
        CastEvent(
          type: CastEventType.activated,
          deviceName: device.friendlyName,
        ),
      );
    }

    if (positionMs > _initialSeekThresholdMs) {
      _pendingInitialSeekMs = positionMs;
      try {
        await _postSoapAction(
          device,
          'Seek',
          DlnaXmlCodec.buildSeekBody(
            serviceType: device.serviceType,
            positionMs: positionMs,
          ),
        );
      } catch (_) {
        // Best-effort initial Seek; TVs that reject Seek before PLAYING are
        // retried once on the first PLAYING poll via _pendingInitialSeekMs.
      }
      if (_disposed || gen != _sessionGen) return;
    }

    _pollTimer = Timer.periodic(_pollInterval, (_) {
      unawaited(_pollOnce(gen));
    });
  }

  /// Sends SOAP `Play` to the active DLNA device, if any.
  Future<void> play() async {
    final device = _activeDevice;
    if (_disposed || device == null) return;
    _lastIsPlaying = true;
    await _postSoapAction(
      device,
      'Play',
      DlnaXmlCodec.buildPlayBody(serviceType: device.serviceType),
    );
  }

  /// Sends SOAP `Pause` to the active DLNA device, if any.
  Future<void> pause() async {
    final device = _activeDevice;
    if (_disposed || device == null) return;
    _lastIsPlaying = false;
    await _postSoapAction(
      device,
      'Pause',
      DlnaXmlCodec.buildPauseBody(serviceType: device.serviceType),
    );
  }

  /// Sends SOAP `Seek` (`REL_TIME`) to [positionMs] on the active DLNA device.
  Future<void> seek(int positionMs) async {
    final device = _activeDevice;
    if (_disposed || device == null) return;
    final targetMs = positionMs < 0 ? 0 : positionMs;
    _pendingInitialSeekMs = null;
    _lastKnownPositionMs = targetMs;
    await _postSoapAction(
      device,
      'Seek',
      DlnaXmlCodec.buildSeekBody(
        serviceType: device.serviceType,
        positionMs: targetMs,
      ),
    );
  }

  /// Stops the active DLNA session, sends best-effort SOAP `Stop`, and
  /// optionally emits [CastEventType.deactivated] with the last known position.
  Future<void> stop({bool emitDeactivated = true}) async {
    _sessionGen++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _pendingInitialSeekMs = null;
    _consecutivePollFailures = 0;
    _lastIsPlaying = false;

    final device = _activeDevice;
    final lastPos = _lastKnownPositionMs;
    _activeDevice = null;

    if (device != null) {
      try {
        await _postSoapAction(
          device,
          'Stop',
          DlnaXmlCodec.buildStopBody(serviceType: device.serviceType),
        );
      } catch (_) {
        // Best-effort Stop; ignore errors if the renderer is already unreachable.
      }
      if (emitDeactivated && !_disposed) {
        _emit(
          CastEvent(type: CastEventType.deactivated, lastPositionMs: lastPos),
        );
      }
    }
  }

  /// Cancels polling and closes the event stream and owned HTTP client.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sessionGen++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _activeDevice = null;
    _pendingInitialSeekMs = null;
    unawaited(_eventController.close());
    if (_ownsDio) {
      _dio.close(force: true);
    }
  }

  Future<void> _pollOnce(int gen) async {
    if (_disposed || gen != _sessionGen) return;
    final device = _activeDevice;
    if (device == null) return;
    if (_inFlightPollGen == gen) return;

    _inFlightPollGen = gen;
    try {
      final posXml = await _postSoapAction(
        device,
        'GetPositionInfo',
        DlnaXmlCodec.buildGetPositionInfoBody(serviceType: device.serviceType),
      );
      if (_disposed || gen != _sessionGen) return;

      final transportXml = await _postSoapAction(
        device,
        'GetTransportInfo',
        DlnaXmlCodec.buildGetTransportInfoBody(serviceType: device.serviceType),
      );
      if (_disposed || gen != _sessionGen) return;

      _consecutivePollFailures = 0;

      final pos = DlnaXmlCodec.parsePositionInfo(posXml);
      final transportState = DlnaXmlCodec.parseTransportState(transportXml);

      if (transportState == DlnaTransportState.playing ||
          transportState == DlnaTransportState.paused) {
        _hasObservedPlaying = true;
      }

      switch (transportState) {
        case DlnaTransportState.playing:
          _lastIsPlaying = true;
        case DlnaTransportState.paused:
        case DlnaTransportState.stopped:
        case DlnaTransportState.noMediaPresent:
        case DlnaTransportState.other:
          _lastIsPlaying = false;
        case DlnaTransportState.transitioning:
          // Preserve previous _lastIsPlaying while buffering/transitioning.
          break;
      }

      var retriedInitialSeek = false;
      final pendingSeekMs = _pendingInitialSeekMs;
      if (pendingSeekMs != null &&
          transportState == DlnaTransportState.playing) {
        _pendingInitialSeekMs = null;
        if (pos.relTimeMs < _initialSeekThresholdMs) {
          retriedInitialSeek = true;
          try {
            await _postSoapAction(
              device,
              'Seek',
              DlnaXmlCodec.buildSeekBody(
                serviceType: device.serviceType,
                positionMs: pendingSeekMs,
              ),
            );
          } catch (_) {
            // Best-effort single retry.
          }
          if (_disposed || gen != _sessionGen) return;
        }
      }

      if (pos.trackDurationMs > 0) {
        _lastDurationMs = pos.trackDurationMs;
      }
      final holdingInitialSeekPosition =
          _pendingInitialSeekMs != null || retriedInitialSeek;
      if (!holdingInitialSeekPosition) {
        if (pos.relTimeMs > 0) {
          _lastKnownPositionMs = pos.relTimeMs;
        } else if ((transportState == DlnaTransportState.playing ||
                transportState == DlnaTransportState.paused) &&
            pos.trackDurationMs > 0) {
          _lastKnownPositionMs = 0;
        }
      }

      if (_hasObservedPlaying &&
          transportState == DlnaTransportState.stopped &&
          _now().difference(_sessionStartedAt) > _externalStopGraceWindow) {
        _pollTimer?.cancel();
        _pollTimer = null;
        if (_lastDurationMs > 0 &&
            _lastKnownPositionMs >= _lastDurationMs - 5000) {
          _lastKnownPositionMs = _lastDurationMs;
          _lastIsPlaying = false;
          _emit(
            CastEvent(
              type: CastEventType.progress,
              positionMs: _lastDurationMs,
              durationMs: _lastDurationMs,
              isPlaying: false,
            ),
          );
          return;
        }
        final lastPos = _lastKnownPositionMs;
        _activeDevice = null;
        _emit(
          CastEvent(type: CastEventType.deactivated, lastPositionMs: lastPos),
        );
        return;
      }

      _emit(
        CastEvent(
          type: CastEventType.progress,
          positionMs: holdingInitialSeekPosition
              ? _lastKnownPositionMs
              : pos.relTimeMs,
          durationMs: pos.trackDurationMs > 0
              ? pos.trackDurationMs
              : _lastDurationMs,
          isPlaying: _lastIsPlaying,
        ),
      );
    } catch (_) {
      if (_disposed || gen != _sessionGen) return;
      _consecutivePollFailures++;
      if (_consecutivePollFailures >= _maxConsecutivePollFailures) {
        _pollTimer?.cancel();
        _pollTimer = null;
        _activeDevice = null;
        _emit(
          const CastEvent(type: CastEventType.failed, reason: 'DLNA 设备连接中断'),
        );
      }
    } finally {
      if (_inFlightPollGen == gen) {
        _inFlightPollGen = null;
      }
    }
  }

  Future<String> _postSoapAction(
    DlnaDevice device,
    String action,
    String soapEnvelope,
  ) async {
    final bytes = utf8.encode(soapEnvelope);
    final response = await _dio.post<String>(
      device.avTransportControlUrl,
      data: bytes,
      options: Options(
        headers: <String, Object>{
          'Content-Type': 'text/xml; charset="utf-8"',
          Headers.contentLengthHeader: bytes.length,
          'SOAPAction': '"${device.serviceType}#$action"',
        },
        responseType: ResponseType.plain,
      ),
    );
    return response.data ?? '';
  }

  void _emit(CastEvent event) {
    if (!_disposed && !_eventController.isClosed) {
      _eventController.add(event);
    }
  }
}

@Riverpod(keepAlive: true)
DlnaCastEngine dlnaCastEngine(Ref ref) {
  final engine = DlnaCastEngine();
  ref.onDispose(engine.dispose);
  return engine;
}
