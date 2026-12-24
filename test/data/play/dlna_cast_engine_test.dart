import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/data/play/dlna_cast_engine.dart';
import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordedSoapCall {
  const _RecordedSoapCall({
    required this.action,
    required this.soapActionHeader,
    required this.contentTypeHeader,
    required this.body,
  });

  final String action;
  final String soapActionHeader;
  final String contentTypeHeader;
  final String body;
}

class _FakeUpnpAvTransportServer {
  _FakeUpnpAvTransportServer._(this._server) {
    _server.listen(_handleRequest);
  }

  static Future<_FakeUpnpAvTransportServer> bind() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeUpnpAvTransportServer._(server);
  }

  final HttpServer _server;
  final calls = <_RecordedSoapCall>[];

  String transportState = 'PLAYING';
  String relTime = '00:00:00';
  String trackDuration = '00:24:00';
  bool failSetAvTransportUri = false;
  bool failPolls = false;
  bool applySeekToRelTime = true;

  FutureOr<void> Function(_RecordedSoapCall call)? onSoapCall;

  String get controlUrl =>
      'http://${_server.address.address}:${_server.port}/upnp/control/AVTransport1';

  DlnaDevice createDevice({
    String usn = 'uuid:xiaomi-tv',
    String friendlyName = '客厅小米电视',
  }) {
    return DlnaDevice(
      usn: usn,
      friendlyName: friendlyName,
      locationUrl:
          'http://${_server.address.address}:${_server.port}/description.xml',
      avTransportControlUrl: controlUrl,
    );
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final rawBody = await utf8.decoder.bind(request).join();
    final soapActionHeader = request.headers.value('soapaction') ?? '';
    final contentTypeHeader = request.headers.value('content-type') ?? '';
    final action = _extractAction(soapActionHeader);

    final recorded = _RecordedSoapCall(
      action: action,
      soapActionHeader: soapActionHeader,
      contentTypeHeader: contentTypeHeader,
      body: rawBody,
    );
    calls.add(recorded);
    await onSoapCall?.call(recorded);

    if (action == 'SetAVTransportURI' && failSetAvTransportUri) {
      request.response
        ..statusCode = HttpStatus.internalServerError
        ..headers.set('Content-Type', 'text/xml; charset="utf-8"')
        ..write(_soapFaultXml('714', 'Illegal MIME-Type'));
      await request.response.close();
      return;
    }

    if ((action == 'GetPositionInfo' || action == 'GetTransportInfo') &&
        failPolls) {
      request.response
        ..statusCode = HttpStatus.internalServerError
        ..headers.set('Content-Type', 'text/xml; charset="utf-8"')
        ..write(_soapFaultXml('501', 'Action Failed'));
      await request.response.close();
      return;
    }

    if (action == 'Seek' && applySeekToRelTime) {
      final match = RegExp(r'<Target>([^<]+)</Target>').firstMatch(rawBody);
      if (match != null) {
        relTime = match.group(1)!;
      }
    }

    final responseXml = switch (action) {
      'GetPositionInfo' => _positionInfoResponseXml(
        relTime: relTime,
        trackDuration: trackDuration,
      ),
      'GetTransportInfo' => _transportInfoResponseXml(transportState),
      _ => _emptyActionResponseXml(action),
    };

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.set('Content-Type', 'text/xml; charset="utf-8"')
      ..write(responseXml);
    await request.response.close();
  }

  static String _extractAction(String soapActionHeader) {
    final cleaned = soapActionHeader.replaceAll('"', '').trim();
    final hashIndex = cleaned.indexOf('#');
    if (hashIndex < 0 || hashIndex == cleaned.length - 1) return cleaned;
    return cleaned.substring(hashIndex + 1);
  }

  static String _emptyActionResponseXml(String action) =>
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body>'
      '<u:${action}Response xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"/>'
      '</s:Body>'
      '</s:Envelope>';

  static String _positionInfoResponseXml({
    required String relTime,
    required String trackDuration,
  }) =>
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body>'
      '<u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
      '<Track>1</Track>'
      '<TrackDuration>$trackDuration</TrackDuration>'
      '<RelTime>$relTime</RelTime>'
      '</u:GetPositionInfoResponse>'
      '</s:Body>'
      '</s:Envelope>';

  static String _transportInfoResponseXml(String currentState) =>
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body>'
      '<u:GetTransportInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
      '<CurrentTransportState>$currentState</CurrentTransportState>'
      '<CurrentTransportStatus>OK</CurrentTransportStatus>'
      '<CurrentSpeed>1</CurrentSpeed>'
      '</u:GetTransportInfoResponse>'
      '</s:Body>'
      '</s:Envelope>';

  static String _soapFaultXml(String code, String description) =>
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
      '<s:Body>'
      '<s:Fault>'
      '<faultcode>s:Client</faultcode>'
      '<faultstring>UPnPError</faultstring>'
      '<detail>'
      '<UPnPError xmlns="urn:schemas-upnp-org:control-1-0">'
      '<errorCode>$code</errorCode>'
      '<errorDescription>$description</errorDescription>'
      '</UPnPError>'
      '</detail>'
      '</s:Fault>'
      '</s:Body>'
      '</s:Envelope>';

  Future<void> close() => _server.close(force: true);
}

class _BrokenProxyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (_) => 'PROXY 127.0.0.1:1';
  }
}

void main() {
  group('DlnaCastEngine', () {
    late _FakeUpnpAvTransportServer server;

    setUp(() async {
      server = await _FakeUpnpAvTransportServer.bind();
    });

    tearDown(() async {
      await server.close();
    });

    test(
      'startCast posts SetAVTransportURI + Play, emits activated, and sends initial Seek when positionMs > 2000',
      () async {
        final engine = DlnaCastEngine(pollInterval: const Duration(hours: 1));
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        final device = server.createDevice();
        await engine.startCast(
          device: device,
          url: 'https://cdn.example.com/ep1.m3u8?a=1&b=2',
          title: '葬送的芙莉莲 第01话',
          positionMs: 90000,
        );

        expect(engine.activeDevice, device);
        expect(server.calls.map((c) => c.action).toList(), [
          'Stop',
          'SetAVTransportURI',
          'Play',
          'Seek',
        ]);
        expect(
          server.calls[0].soapActionHeader,
          '"urn:schemas-upnp-org:service:AVTransport:1#Stop"',
        );
        expect(
          server.calls[1].soapActionHeader,
          '"urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI"',
        );
        expect(server.calls[1].contentTypeHeader, contains('text/xml'));
        expect(
          server.calls[1].contentTypeHeader.toLowerCase(),
          contains('utf-8'),
        );
        expect(
          server.calls[1].body,
          contains('https://cdn.example.com/ep1.m3u8?a=1&amp;b=2'),
        );
        expect(server.calls[1].body, contains('葬送的芙莉莲 第01话'));
        expect(
          server.calls[2].soapActionHeader,
          '"urn:schemas-upnp-org:service:AVTransport:1#Play"',
        );
        expect(
          server.calls[3].soapActionHeader,
          '"urn:schemas-upnp-org:service:AVTransport:1#Seek"',
        );
        expect(server.calls[3].body, contains('<Unit>REL_TIME</Unit>'));
        expect(server.calls[3].body, contains('<Target>00:01:30</Target>'));

        await Future<void>.delayed(Duration.zero);
        expect(events, hasLength(1));
        expect(events.single.type, CastEventType.activated);
        expect(events.single.deviceName, '客厅小米电视');

        // Switching episodes on the same device at positionMs = 0 does not emit
        // a spurious deactivated or duplicate activated event, nor send Seek.
        server.calls.clear();
        await engine.startCast(
          device: device,
          url: 'https://cdn.example.com/ep2.m3u8',
          title: '葬送的芙莉莲 第02话',
          positionMs: 0,
        );
        await Future<void>.delayed(Duration.zero);
        expect(server.calls.map((c) => c.action).toList(), [
          'Stop',
          'SetAVTransportURI',
          'Play',
        ]);
        expect(events, hasLength(1));
      },
    );

    test(
      'periodic polling posts GetPositionInfo + GetTransportInfo and emits progress events',
      () async {
        server
          ..relTime = '00:01:35'
          ..trackDuration = '00:24:00'
          ..transportState = 'PLAYING';

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
        );
        addTearDown(engine.dispose);

        final progressCompleter = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          if (event.type == CastEventType.progress &&
              !progressCompleter.isCompleted) {
            progressCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );

        final progress = await progressCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(progress.positionMs, 95000);
        expect(progress.durationMs, 1440000);
        expect(progress.isPlaying, isTrue);

        final actionNames = server.calls.map((c) => c.action).toList();
        expect(actionNames, contains('GetPositionInfo'));
        expect(actionNames, contains('GetTransportInfo'));
      },
    );

    test(
      'retries initial Seek once when first PLAYING poll still reports relTimeMs < 2000',
      () async {
        // Simulate a TV that ignores pre-playing Seek (relTime stays at 00:00:01)
        // until the retry Seek arrives once PLAYING starts.
        var seekCount = 0;
        server
          ..applySeekToRelTime = false
          ..relTime = '00:00:01'
          ..trackDuration = '00:24:00'
          ..transportState = 'TRANSITIONING'
          ..onSoapCall = (call) {
            if (call.action == 'Seek') {
              seekCount++;
              if (seekCount >= 2) {
                server.relTime = '00:01:30';
              }
            }
          };

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
        );
        addTearDown(engine.dispose);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
          positionMs: 90000,
        );

        // First Seek was sent during startCast while TRANSITIONING.
        expect(seekCount, 1);

        // Let one poll happen while still TRANSITIONING — should not consume retry yet.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(seekCount, 1);

        // Now TV enters PLAYING while still at 00:00:01 (< 2000ms) -> triggers 1 retry Seek.
        server.transportState = 'PLAYING';
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(seekCount, 2);

        final seekCalls = server.calls
            .where((c) => c.action == 'Seek')
            .toList();
        expect(seekCalls, hasLength(2));
        expect(seekCalls[1].body, contains('<Target>00:01:30</Target>'));

        // Even if the user later scrubs back below 2000ms on TV remote, it will not retry again.
        server.relTime = '00:00:00';
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(seekCount, 2);
      },
    );

    test(
      'pause, play, and seek send corresponding SOAP AVTransport actions',
      () async {
        final engine = DlnaCastEngine(pollInterval: const Duration(hours: 1));
        addTearDown(engine.dispose);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        server.calls.clear();

        await engine.pause();
        await engine.play();
        await engine.seek(120000);

        expect(server.calls.map((c) => c.action).toList(), [
          'Pause',
          'Play',
          'Seek',
        ]);
        expect(server.calls[2].body, contains('<Unit>REL_TIME</Unit>'));
        expect(server.calls[2].body, contains('<Target>00:02:00</Target>'));
      },
    );

    test(
      'stop sends SOAP Stop, cancels polling, clears activeDevice, and emits deactivated with lastPositionMs',
      () async {
        server
          ..relTime = '00:01:35'
          ..trackDuration = '00:24:00'
          ..transportState = 'PLAYING';

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
        );
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final firstProgress = Completer<void>();
        final sub = engine.events.listen((event) {
          events.add(event);
          if (event.type == CastEventType.progress &&
              !firstProgress.isCompleted) {
            firstProgress.complete();
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        await firstProgress.future.timeout(const Duration(seconds: 2));

        await engine.stop();
        await Future<void>.delayed(Duration.zero);

        expect(engine.activeDevice, isNull);
        expect(server.calls.last.action, 'Stop');
        final deactivated = events
            .where((e) => e.type == CastEventType.deactivated)
            .toList();
        expect(deactivated, hasLength(1));
        expect(deactivated.single.lastPositionMs, 95000);

        // Verify polling is stopped and no more requests arrive.
        final callCountAfterStop = server.calls.length;
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(server.calls, hasLength(callCountAfterStop));
      },
    );

    test(
      'stop(emitDeactivated: false) stops session without emitting deactivated',
      () async {
        final engine = DlnaCastEngine(pollInterval: const Duration(hours: 1));
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
          positionMs: 45000,
        );
        await engine.stop(emitDeactivated: false);
        await Future<void>.delayed(Duration.zero);

        expect(engine.activeDevice, isNull);
        expect(server.calls.last.action, 'Stop');
        expect(
          events.where((e) => e.type == CastEventType.deactivated),
          isEmpty,
        );
      },
    );

    test(
      'external TV STOPPED transition after PLAYING outside 5s grace window cancels polling and emits deactivated',
      () async {
        var fakeNow = DateTime.utc(2026, 12, 24, 12, 0, 0);
        server
          ..relTime = '00:01:35'
          ..trackDuration = '00:24:00'
          ..transportState = 'PLAYING';

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
          now: () => fakeNow,
        );
        addTearDown(engine.dispose);

        final firstProgress = Completer<void>();
        final deactivatedCompleter = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          if (event.type == CastEventType.progress &&
              !firstProgress.isCompleted) {
            firstProgress.complete();
          }
          if (event.type == CastEventType.deactivated &&
              !deactivatedCompleter.isCompleted) {
            deactivatedCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        await firstProgress.future.timeout(const Duration(seconds: 2));

        // Within the 5-second startup grace window, a transient STOPPED does not disconnect.
        fakeNow = fakeNow.add(const Duration(seconds: 2));
        server.transportState = 'STOPPED';
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(deactivatedCompleter.isCompleted, isFalse);
        expect(engine.activeDevice, isNotNull);

        // Outside the 5-second grace window, external STOPPED (even when TV resets RelTime to 0)
        // cleanly disconnects and preserves lastPositionMs = 95000.
        server.relTime = '00:00:00';
        fakeNow = fakeNow.add(const Duration(seconds: 4));
        final deactivated = await deactivatedCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(deactivated.lastPositionMs, 95000);
        expect(engine.activeDevice, isNull);

        final countAfterDisconnect = server.calls.length;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.calls, hasLength(countAfterDisconnect));
      },
    );

    test(
      'emits failed and rethrows when SetAVTransportURI returns HTTP 500 SOAP Fault',
      () async {
        server.failSetAvTransportUri = true;

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
        );
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        await expectLater(
          engine.startCast(
            device: server.createDevice(),
            url: 'https://cdn.example.com/ep1.m3u8',
          ),
          throwsA(anything),
        );
        await Future<void>.delayed(Duration.zero);

        expect(engine.activeDevice, isNull);
        expect(events, hasLength(1));
        expect(events.single.type, CastEventType.failed);
        expect(events.single.reason, contains('DLNA 投屏启动失败'));
      },
    );

    test(
      'emits failed and cancels polling after 3 consecutive poll errors',
      () async {
        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 40),
        );
        addTearDown(engine.dispose);

        final failedCompleter = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          if (event.type == CastEventType.failed &&
              !failedCompleter.isCompleted) {
            failedCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );

        server.failPolls = true;
        final failed = await failedCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(failed.reason, 'DLNA 设备连接中断');
        expect(engine.activeDevice, isNull);

        final countAfterFailure = server.calls.length;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.calls, hasLength(countAfterFailure));
      },
    );

    test(
      'default Dio bypasses global HTTP proxy and dlnaCastEngineProvider disposes cleanly',
      () async {
        await HttpOverrides.runZoned(() async {
          final container = ProviderContainer();
          final engine = container.read(dlnaCastEngineProvider);
          expect(engine, isA<DlnaCastEngine>());

          await engine.startCast(
            device: server.createDevice(),
            url: 'https://cdn.example.com/ep1.m3u8',
          );
          expect(engine.activeDevice, isNotNull);

          container.dispose();
          expect(engine.activeDevice, isNull);
        }, createHttpClient: _BrokenProxyHttpOverrides().createHttpClient);
      },
    );

    test(
      'resets consecutive poll failure count when an intermediate poll succeeds',
      () async {
        var positionPollIndex = 0;
        server.onSoapCall = (call) {
          if (call.action == 'GetPositionInfo') {
            positionPollIndex++;
            // Fail polls 1 & 2, succeed on poll 3, fail on polls 4, 5, 6 -> fail only on 6.
            server.failPolls = positionPollIndex != 3;
          }
        };

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 35),
        );
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final failedCompleter = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          events.add(event);
          if (event.type == CastEventType.failed &&
              !failedCompleter.isCompleted) {
            failedCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
        );

        final failed = await failedCompleter.future.timeout(
          const Duration(seconds: 3),
        );
        expect(failed.reason, 'DLNA 设备连接中断');
        expect(positionPollIndex, 6);
        expect(
          events.where((e) => e.type == CastEventType.progress),
          hasLength(1),
        );
      },
    );

    test(
      'guards overlapping in-flight polls and discards stale poll responses across session changes',
      () async {
        var inFlightPositionPolls = 0;
        var maxConcurrentPositionPolls = 0;
        final slowPollStarted = Completer<void>();
        final releaseSlowPoll = Completer<void>();

        server.onSoapCall = (call) async {
          if (call.action == 'GetPositionInfo') {
            inFlightPositionPolls++;
            if (inFlightPositionPolls > maxConcurrentPositionPolls) {
              maxConcurrentPositionPolls = inFlightPositionPolls;
            }
            if (!slowPollStarted.isCompleted) {
              slowPollStarted.complete();
              await releaseSlowPoll.future;
            }
            inFlightPositionPolls--;
          }
        };

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 20),
        );
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(usn: 'uuid:tv-a', friendlyName: '客厅小米电视'),
          url: 'https://cdn.example.com/ep1.m3u8',
        );

        await slowPollStarted.future.timeout(const Duration(seconds: 2));
        // Wait several poll intervals while the first poll is blocked.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(maxConcurrentPositionPolls, 1);

        // Stop the session while the slow poll is still in flight, then release it.
        final stopFuture = engine.stop();
        releaseSlowPoll.complete();
        await stopFuture;
        await Future<void>.delayed(const Duration(milliseconds: 40));

        // Stale poll from earlier generation must not emit progress after stop.
        expect(events.where((e) => e.type == CastEventType.progress), isEmpty);
      },
    );

    test(
      'switching to a different DLNA device sends Stop to previousDevice and emits activated for the new device without spurious deactivated',
      () async {
        final serverB = await _FakeUpnpAvTransportServer.bind();
        addTearDown(serverB.close);

        final engine = DlnaCastEngine(pollInterval: const Duration(hours: 1));
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        final deviceA = server.createDevice(
          usn: 'uuid:tv-a',
          friendlyName: '客厅小米电视',
        );
        final deviceB = serverB.createDevice(
          usn: 'uuid:tv-b',
          friendlyName: '卧室索尼电视',
        );

        await engine.startCast(
          device: deviceA,
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        server.calls.clear();

        await engine.startCast(
          device: deviceB,
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Previous deviceA received best-effort Stop, and deviceB received pre-Stop + SetAVTransportURI + Play.
        expect(server.calls.map((c) => c.action).toList(), ['Stop']);
        expect(serverB.calls.map((c) => c.action).toList(), [
          'Stop',
          'SetAVTransportURI',
          'Play',
        ]);
        expect(engine.activeDevice, deviceB);
        expect(events.map((e) => e.type).toList(), [
          CastEventType.activated,
          CastEventType.activated,
        ]);
        expect(events.map((e) => e.deviceName).toList(), ['客厅小米电视', '卧室索尼电视']);
      },
    );

    test(
      'retries SetAVTransportURI with empty CurrentURIMetaData when DIDL-Lite metadata is rejected with SOAP 500',
      () async {
        var setUriAttempts = 0;
        server.onSoapCall = (call) {
          if (call.action == 'SetAVTransportURI') {
            setUriAttempts++;
            // Fail first attempt (non-empty DIDL-Lite), accept second attempt (empty metadata).
            server.failSetAvTransportUri = call.body.contains('DIDL-Lite');
          }
        };

        final engine = DlnaCastEngine(pollInterval: const Duration(hours: 1));
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final sub = engine.events.listen(events.add);
        addTearDown(sub.cancel);

        final device = server.createDevice();
        await engine.startCast(
          device: device,
          url: 'https://cdn.example.com/ep1.mp4',
          title: '第01话',
        );
        await Future<void>.delayed(Duration.zero);

        expect(setUriAttempts, 2);
        expect(engine.activeDevice, device);
        expect(server.calls.map((c) => c.action).toList(), [
          'Stop',
          'SetAVTransportURI',
          'SetAVTransportURI',
          'Play',
        ]);
        expect(server.calls[1].body, contains('DIDL-Lite'));
        expect(
          server.calls[2].body,
          contains('<CurrentURIMetaData></CurrentURIMetaData>'),
        );
        expect(events.map((e) => e.type).toList(), [CastEventType.activated]);
      },
    );

    test(
      'preserves initial resume positionMs across TRANSITIONING polls when TV reports relTime = 00:00:01',
      () async {
        server
          ..applySeekToRelTime = false
          ..relTime = '00:00:01'
          ..trackDuration = '00:24:00'
          ..transportState = 'TRANSITIONING';

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 35),
        );
        addTearDown(engine.dispose);

        final progressCompleter = Completer<CastEvent>();
        final deactivatedCompleter = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          if (event.type == CastEventType.progress &&
              !progressCompleter.isCompleted) {
            progressCompleter.complete(event);
          }
          if (event.type == CastEventType.deactivated &&
              !deactivatedCompleter.isCompleted) {
            deactivatedCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await engine.startCast(
          device: server.createDevice(),
          url: 'https://cdn.example.com/ep1.m3u8',
          positionMs: 900000, // 15:00
        );

        final progress = await progressCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(progress.positionMs, 900000);

        await engine.stop();
        final deactivated = await deactivatedCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(deactivated.lastPositionMs, 900000);
      },
    );

    test(
      'natural EOF STOPPED within last 5s keeps activeDevice, cancels polling, and emits progress(durationMs, isPlaying: false)',
      () async {
        var fakeNow = DateTime.utc(2026, 12, 24, 12, 0, 0);
        server
          ..relTime = '00:23:57'
          ..trackDuration = '00:24:00'
          ..transportState = 'PLAYING';

        final engine = DlnaCastEngine(
          pollInterval: const Duration(milliseconds: 35),
          now: () => fakeNow,
        );
        addTearDown(engine.dispose);

        final events = <CastEvent>[];
        final firstPlayingPoll = Completer<void>();
        final eofProgress = Completer<CastEvent>();
        final sub = engine.events.listen((event) {
          events.add(event);
          if (event.type == CastEventType.progress) {
            if ((event.isPlaying ?? false) && !firstPlayingPoll.isCompleted) {
              firstPlayingPoll.complete();
            } else if (!(event.isPlaying ?? true) &&
                event.positionMs == 1440000 &&
                !eofProgress.isCompleted) {
              eofProgress.complete(event);
            }
          }
        });
        addTearDown(sub.cancel);

        final device = server.createDevice();
        await engine.startCast(
          device: device,
          url: 'https://cdn.example.com/ep1.m3u8',
        );
        await firstPlayingPoll.future.timeout(const Duration(seconds: 2));

        // Advance past 5s grace window and simulate TV finishing episode (STOPPED with RelTime reset to 00:00:00).
        fakeNow = fakeNow.add(const Duration(seconds: 10));
        server
          ..relTime = '00:00:00'
          ..transportState = 'STOPPED';

        final eof = await eofProgress.future.timeout(
          const Duration(seconds: 2),
        );
        expect(eof.positionMs, 1440000);
        expect(eof.durationMs, 1440000);
        expect(eof.isPlaying, isFalse);
        expect(engine.activeDevice, device);
        expect(
          events.where((e) => e.type == CastEventType.deactivated),
          isEmpty,
        );

        // Verify polling is cancelled until next episode startCast.
        final callsAfterEof = server.calls.length;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.calls, hasLength(callsAfterEof));
      },
    );
  });
}
