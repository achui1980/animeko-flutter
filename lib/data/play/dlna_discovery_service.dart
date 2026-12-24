import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'android_multicast_channel.dart';
import 'dlna_models.dart';

part 'dlna_discovery_service.g.dart';

/// Parses HTTP-style headers from a raw SSDP UDP datagram into lowercased keys.
Map<String, String> parseSsdpHeaders(String datagramText) {
  final headers = <String, String>{};
  final lines = datagramText.split(RegExp(r'\r?\n'));
  var isFirstLine = true;
  for (final rawLine in lines) {
    if (isFirstLine) {
      isFirstLine = false;
      // Skip the HTTP/1.1 status or request start-line when present.
      final upper = rawLine.trimLeft().toUpperCase();
      if (upper.startsWith('HTTP/') ||
          upper.startsWith('NOTIFY ') ||
          upper.startsWith('M-SEARCH ')) {
        continue;
      }
    }
    if (rawLine.trim().isEmpty) break;
    final colonIndex = rawLine.indexOf(':');
    if (colonIndex <= 0) continue;
    final key = rawLine.substring(0, colonIndex).trim().toLowerCase();
    final value = rawLine.substring(colonIndex + 1).trim();
    if (key.isNotEmpty) {
      headers[key] = value;
    }
  }
  return headers;
}

/// Thin abstraction over [RawDatagramSocket] so unit tests can inject a
/// deterministic UDP transport without real LAN multicast sockets.
abstract interface class DlnaUdpSocket {
  Stream<Uint8List> get datagrams;

  int send(List<int> buffer, InternetAddress address, int port);

  void close();
}

class _RawDlnaUdpSocket implements DlnaUdpSocket {
  _RawDlnaUdpSocket(this._socket) {
    _subscription = _socket.listen(
      (event) {
        if (event == RawSocketEvent.read) {
          Datagram? datagram;
          while ((datagram = _socket.receive()) != null) {
            if (!_controller.isClosed) {
              _controller.add(datagram!.data);
            }
          }
        }
      },
      onError: (_) {},
      onDone: () {
        if (!_controller.isClosed) {
          unawaited(_controller.close());
        }
      },
    );
  }

  final RawDatagramSocket _socket;
  final _controller = StreamController<Uint8List>.broadcast();
  StreamSubscription<RawSocketEvent>? _subscription;

  @override
  Stream<Uint8List> get datagrams => _controller.stream;

  @override
  int send(List<int> buffer, InternetAddress address, int port) =>
      _socket.send(buffer, address, port);

  @override
  void close() {
    unawaited(_subscription?.cancel());
    _socket.close();
    if (!_controller.isClosed) {
      unawaited(_controller.close());
    }
  }
}

/// Discovers UPnP/DLNA `AVTransport` MediaRenderers on the local network via
/// SSDP UDP multicast (`239.255.255.250:1900`) and direct LAN XML fetches.
class DlnaDiscoveryService {
  DlnaDiscoveryService({
    AndroidMulticastChannel? multicastChannel,
    Dio? dio,
    Future<DlnaUdpSocket> Function()? socketFactory,
    Duration resendDelay = const Duration(milliseconds: 800),
  }) : _multicastChannel = multicastChannel ?? AndroidMulticastChannel(),
       _dio = dio ?? createDirectLanDio(),
       _socketFactory = socketFactory ?? _defaultSocketFactory,
       _resendDelay = resendDelay;

  static final InternetAddress _ssdpMulticastAddress = InternetAddress(
    '239.255.255.250',
  );
  static const int _ssdpPort = 1900;
  static const List<String> _searchTargets = <String>[
    'urn:schemas-upnp-org:service:AVTransport:1',
    'urn:schemas-upnp-org:device:MediaRenderer:1',
  ];

  final AndroidMulticastChannel _multicastChannel;
  final Dio _dio;
  final Future<DlnaUdpSocket> Function() _socketFactory;
  final Duration _resendDelay;

  static Future<DlnaUdpSocket> _defaultSocketFactory() async {
    final rawSocket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    return _RawDlnaUdpSocket(rawSocket);
  }

  /// Scans the LAN for DLNA MediaRenderers until [timeout] elapses or the
  /// returned stream subscription is cancelled, emitting progressive snapshots
  /// sorted by [DlnaDevice.friendlyName].
  Stream<List<DlnaDevice>> discover({
    Duration timeout = const Duration(seconds: 4),
  }) {
    late final StreamController<List<DlnaDevice>> controller;
    var closed = false;
    Future<void>? acquireFuture;
    DlnaUdpSocket? socket;
    StreamSubscription<Uint8List>? datagramSub;
    Timer? resendTimer;
    Timer? timeoutTimer;
    Future<void>? cleanupFuture;

    final inFlightLocations = <String>{};
    final completedLocations = <String>{};
    final inFlightRootUsns = <String>{};
    final discoveredRootUsns = <String>{};
    final discoveredDevices = <DlnaDevice>{};

    Future<void> cleanup() {
      return cleanupFuture ??= () async {
        closed = true;
        resendTimer?.cancel();
        timeoutTimer?.cancel();
        await datagramSub?.cancel();
        socket?.close();
        final pendingAcquire = acquireFuture;
        if (pendingAcquire != null) {
          acquireFuture = null;
          try {
            await pendingAcquire;
          } catch (_) {}
          await _multicastChannel.release();
        }
      }();
    }

    void sendMSearchBurst(DlnaUdpSocket activeSocket) {
      if (closed) return;
      for (final target in _searchTargets) {
        final payload = utf8.encode(_buildMSearchRequest(target));
        try {
          activeSocket.send(payload, _ssdpMulticastAddress, _ssdpPort);
        } catch (_) {
          // Best-effort UDP send; ignore transient interface errors.
        }
      }
    }

    Future<void> handleDatagram(Uint8List data) async {
      if (closed) return;
      final text = utf8.decode(data, allowMalformed: true);
      if (text.trimLeft().toUpperCase().startsWith('M-SEARCH ')) {
        return;
      }

      final headers = parseSsdpHeaders(text);
      final rawLocation = headers['location']?.trim();
      if (rawLocation == null || rawLocation.isEmpty) return;

      final uri = Uri.tryParse(rawLocation);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) return;
      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') return;
      if (!isPrivateLanHost(uri.host)) return;

      final locationKey = uri.toString();
      if (completedLocations.contains(locationKey) ||
          !inFlightLocations.add(locationKey)) {
        return;
      }

      final rootUsn = _extractRootUsn(headers['usn']);
      if (rootUsn != null &&
          (discoveredRootUsns.contains(rootUsn) ||
              !inFlightRootUsns.add(rootUsn))) {
        inFlightLocations.remove(locationKey);
        return;
      }

      try {
        final body = await _fetchDeviceDescription(locationKey);
        completedLocations.add(locationKey);
        if (closed || body == null || body.isEmpty) return;

        final device = DlnaXmlCodec.parseDeviceDescription(
          body,
          locationUrl: locationKey,
          fallbackUsn: rootUsn,
        );
        if (device == null || closed) return;

        if (rootUsn != null) {
          discoveredRootUsns.add(rootUsn);
        }
        discoveredRootUsns.add(device.usn);

        if (discoveredDevices.add(device) && !controller.isClosed) {
          final sorted = discoveredDevices.toList()
            ..sort((a, b) {
              final byName = a.friendlyName.compareTo(b.friendlyName);
              return byName != 0 ? byName : a.usn.compareTo(b.usn);
            });
          controller.add(List<DlnaDevice>.unmodifiable(sorted));
        }
      } catch (_) {
        // Ignore unreachable or malformed LAN endpoints without failing scan.
      } finally {
        inFlightLocations.remove(locationKey);
        if (rootUsn != null) {
          inFlightRootUsns.remove(rootUsn);
        }
      }
    }

    Future<void> start() async {
      acquireFuture = _multicastChannel.acquire();
      try {
        await acquireFuture;
      } catch (_) {}
      if (closed) return;

      try {
        socket = await _socketFactory();
      } catch (_) {
        await cleanup();
        if (!controller.isClosed) {
          await controller.close();
        }
        return;
      }

      if (closed) {
        socket?.close();
        return;
      }

      datagramSub = socket!.datagrams.listen((bytes) {
        unawaited(handleDatagram(bytes));
      }, onError: (_) {});

      sendMSearchBurst(socket!);
      if (_resendDelay < timeout) {
        resendTimer = Timer(_resendDelay, () {
          final activeSocket = socket;
          if (!closed && activeSocket != null) {
            sendMSearchBurst(activeSocket);
          }
        });
      }

      timeoutTimer = Timer(timeout, () async {
        await cleanup();
        if (!controller.isClosed) {
          await controller.close();
        }
      });
    }

    controller = StreamController<List<DlnaDevice>>(
      onListen: () {
        unawaited(start());
      },
      onCancel: cleanup,
    );

    return controller.stream;
  }

  Future<String?> _fetchDeviceDescription(String url) async {
    final cancelToken = CancelToken();
    final response = await _dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(responseType: ResponseType.stream),
    );
    final stream = response.data?.stream;
    if (stream == null) return null;

    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (builder.length + chunk.length > DlnaXmlCodec.maxDescriptionXmlBytes) {
        cancelToken.cancel('DLNA description exceeded 512 KB');
        return null;
      }
      builder.add(chunk);
    }
    if (builder.isEmpty) return null;
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  static String _buildMSearchRequest(String searchTarget) =>
      'M-SEARCH * HTTP/1.1\r\n'
      'HOST: 239.255.255.250:$_ssdpPort\r\n'
      'MAN: "ssdp:discover"\r\n'
      'MX: 2\r\n'
      'ST: $searchTarget\r\n'
      '\r\n';

  static String? _extractRootUsn(String? rawUsn) {
    final trimmed = rawUsn?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final separatorIndex = trimmed.indexOf('::');
    if (separatorIndex <= 0) return trimmed;
    return trimmed.substring(0, separatorIndex).trim();
  }
}

@Riverpod(keepAlive: true)
DlnaDiscoveryService dlnaDiscoveryService(Ref ref) {
  return DlnaDiscoveryService(
    multicastChannel: ref.watch(androidMulticastChannelProvider),
  );
}
