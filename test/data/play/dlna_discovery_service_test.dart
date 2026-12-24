import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:animeko_flutter/data/play/android_multicast_channel.dart';
import 'package:animeko_flutter/data/play/dlna_discovery_service.dart';
import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SentPacket {
  const _SentPacket({
    required this.payload,
    required this.address,
    required this.port,
  });

  final String payload;
  final InternetAddress address;
  final int port;
}

class _FakeDlnaUdpSocket implements DlnaUdpSocket {
  final _controller = StreamController<Uint8List>.broadcast();
  final sentPackets = <_SentPacket>[];
  bool isClosed = false;

  @override
  Stream<Uint8List> get datagrams => _controller.stream;

  @override
  int send(List<int> buffer, InternetAddress address, int port) {
    sentPackets.add(
      _SentPacket(payload: utf8.decode(buffer), address: address, port: port),
    );
    return buffer.length;
  }

  void emitSsdpResponse(String rawDatagram) {
    if (!isClosed && !_controller.isClosed) {
      _controller.add(Uint8List.fromList(utf8.encode(rawDatagram)));
    }
  }

  @override
  void close() {
    isClosed = true;
    unawaited(_controller.close());
  }
}

class _RecordingMulticastChannel extends AndroidMulticastChannel {
  final events = <String>[];

  @override
  Future<void> acquire() async {
    events.add('acquire');
  }

  @override
  Future<void> release() async {
    events.add('release');
  }
}

class _DelayedAcquireMulticastChannel extends AndroidMulticastChannel {
  _DelayedAcquireMulticastChannel(this._gate, this._events);

  final Future<void> _gate;
  final List<String> _events;

  @override
  Future<void> acquire() async {
    await _gate;
    _events.add('acquire');
  }

  @override
  Future<void> release() async {
    _events.add('release');
  }
}

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this._handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return await _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

String _mediaRendererXml({
  required String udn,
  required String friendlyName,
  String controlUrl = '/upnp/control/rendertransport1',
}) =>
    '''<?xml version="1.0" encoding="utf-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>$friendlyName</friendlyName>
    <UDN>$udn</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>$controlUrl</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

const _routerIgdXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType>
    <friendlyName>Home Router</friendlyName>
    <UDN>uuid:router-1</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/ctl/IPConn</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

void main() {
  group('parseSsdpHeaders', () {
    test('extracts case-insensitive headers from SSDP 200 OK datagrams', () {
      const datagram =
          'HTTP/1.1 200 OK\r\n'
          'CACHE-CONTROL: max-age=1800\r\n'
          'Location: http://192.168.1.88:49152/description.xml\r\n'
          'ST: urn:schemas-upnp-org:service:AVTransport:1\r\n'
          'Usn: uuid:tv-1::urn:schemas-upnp-org:service:AVTransport:1\r\n'
          '\r\n';

      final headers = parseSsdpHeaders(datagram);
      expect(headers['location'], 'http://192.168.1.88:49152/description.xml');
      expect(
        headers['usn'],
        'uuid:tv-1::urn:schemas-upnp-org:service:AVTransport:1',
      );
      expect(headers['st'], 'urn:schemas-upnp-org:service:AVTransport:1');
    });
  });

  group('DlnaDiscoveryService', () {
    test(
      'acquires/releases multicast lock, sends 2 M-SEARCH bursts, deduplicates fetches, sorts devices, and ignores failures',
      () async {
        final multicast = _RecordingMulticastChannel();
        final fakeSocket = _FakeDlnaUdpSocket();
        final fetchedUrls = <String>[];

        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((options) {
            final url = options.uri.toString();
            fetchedUrls.add(url);
            if (url == 'http://192.168.1.88:49152/desc.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(
                  udn: 'uuid:xiaomi-tv',
                  friendlyName: '客厅小米电视',
                ),
                200,
              );
            }
            if (url == 'http://192.168.1.99:49152/desc.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(udn: 'uuid:sony-tv', friendlyName: '书房索尼电视'),
                200,
              );
            }
            if (url == 'http://192.168.1.1:5000/igd.xml') {
              return ResponseBody.fromString(_routerIgdXml, 200);
            }
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionTimeout,
            );
          });

        final service = DlnaDiscoveryService(
          multicastChannel: multicast,
          dio: dio,
          socketFactory: () async => fakeSocket,
          resendDelay: const Duration(milliseconds: 30),
        );

        final snapshots = <List<DlnaDevice>>[];
        final done = Completer<void>();
        final sub = service
            .discover(timeout: const Duration(milliseconds: 90))
            .listen(snapshots.add, onDone: done.complete);
        addTearDown(sub.cancel);

        // Give start() a microtask turn to acquire lock and bind socket.
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(multicast.events, ['acquire']);

        // Emit Xiaomi TV first (plus duplicate UDP responses for same LOCATION
        // and same root USN on an alternate path),
        // an unreachable TV, a router IGD, a non-HTTP location, and Sony TV.
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.88:49152/desc.xml\r\n'
          'USN: uuid:xiaomi-tv::urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.88:49152/desc.xml\r\n'
          'USN: uuid:xiaomi-tv::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.88:49152/alt-desc.xml\r\n'
          'USN: uuid:xiaomi-tv::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.250:49152/dead.xml\r\n'
          'USN: uuid:dead-tv::urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.1:5000/igd.xml\r\n'
          'USN: uuid:router-1::urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: ftp://192.168.1.77:21/desc.xml\r\n'
          'USN: uuid:ftp-box\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.99:49152/desc.xml\r\n'
          'USN: uuid:sony-tv::urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n',
        );

        await done.future;

        // Multicast lock acquired once and released once at completion, socket closed.
        expect(multicast.events, ['acquire', 'release']);
        expect(fakeSocket.isClosed, isTrue);

        // 2 bursts * 2 search targets = 4 SSDP M-SEARCH datagrams to 239.255.255.250:1900.
        expect(fakeSocket.sentPackets, hasLength(4));
        for (final packet in fakeSocket.sentPackets) {
          expect(packet.address.address, '239.255.255.250');
          expect(packet.port, 1900);
          expect(packet.payload, contains('M-SEARCH * HTTP/1.1\r\n'));
          expect(packet.payload, contains('MAN: "ssdp:discover"\r\n'));
          expect(packet.payload, contains('MX: 2\r\n'));
        }
        expect(
          fakeSocket.sentPackets.where(
            (p) => p.payload.contains(
              'ST: urn:schemas-upnp-org:service:AVTransport:1\r\n',
            ),
          ),
          hasLength(2),
        );
        expect(
          fakeSocket.sentPackets.where(
            (p) => p.payload.contains(
              'ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n',
            ),
          ),
          hasLength(2),
        );

        // Xiaomi desc.xml was only fetched once and alt-desc.xml was skipped via USN dedup.
        expect(
          fetchedUrls.where((u) => u == 'http://192.168.1.88:49152/desc.xml'),
          hasLength(1),
        );
        expect(
          fetchedUrls,
          isNot(contains('http://192.168.1.88:49152/alt-desc.xml')),
        );

        // Final snapshot contains both renderers sorted by friendlyName ('书房索尼电视' < '客厅小米电视').
        expect(snapshots, isNotEmpty);
        final finalList = snapshots.last;
        expect(finalList.map((d) => d.friendlyName).toList(), [
          '书房索尼电视',
          '客厅小米电视',
        ]);
      },
    );

    test(
      'releases multicast lock and closes socket immediately when cancelled',
      () async {
        final multicast = _RecordingMulticastChannel();
        final fakeSocket = _FakeDlnaUdpSocket();
        final service = DlnaDiscoveryService(
          multicastChannel: multicast,
          dio: Dio()
            ..httpClientAdapter = _StubHttpAdapter(
              (_) => ResponseBody.fromString('', 404),
            ),
          socketFactory: () async => fakeSocket,
        );

        final sub = service
            .discover(timeout: const Duration(seconds: 10))
            .listen((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(multicast.events, ['acquire']);
        expect(fakeSocket.isClosed, isFalse);

        await sub.cancel();

        expect(multicast.events, ['acquire', 'release']);
        expect(fakeSocket.isClosed, isTrue);
      },
    );

    test(
      'releases multicast lock even if cancelled while acquire is in flight',
      () async {
        final acquireGate = Completer<void>();
        final events = <String>[];
        final slowMulticast = _DelayedAcquireMulticastChannel(
          acquireGate.future,
          events,
        );
        final fakeSocket = _FakeDlnaUdpSocket();
        final service = DlnaDiscoveryService(
          multicastChannel: slowMulticast,
          dio: Dio()
            ..httpClientAdapter = _StubHttpAdapter(
              (_) => ResponseBody.fromString('', 404),
            ),
          socketFactory: () async => fakeSocket,
        );

        final sub = service.discover().listen((_) {});
        final cancelFuture = sub.cancel();
        acquireGate.complete();
        await cancelFuture;

        expect(events, ['acquire', 'release']);
      },
    );

    test('dlnaDiscoveryServiceProvider provides DlnaDiscoveryService', () {
      final multicast = _RecordingMulticastChannel();
      final container = ProviderContainer(
        overrides: [
          androidMulticastChannelProvider.overrideWithValue(multicast),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(dlnaDiscoveryServiceProvider);
      expect(service, isA<DlnaDiscoveryService>());
    });

    test(
      'rejects public IP and external hostname LOCATION / controlURL, enforces 512 KB cap, tolerates acquire() failure, and tie-breaks equal friendlyName by usn',
      () async {
        final fakeSocket = _FakeDlnaUdpSocket();
        final fetchedUrls = <String>[];
        final oversizedPadding = 'X' * (512 * 1024 + 1024);

        final dio = Dio()
          ..httpClientAdapter = _StubHttpAdapter((options) {
            final url = options.uri.toString();
            fetchedUrls.add(url);
            if (url == 'http://192.168.1.40:49152/ssrf-ip.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(
                  udn: 'uuid:ssrf-ip',
                  friendlyName: 'SSRF IP TV',
                  controlUrl: 'http://8.8.8.8:80/upnp/control',
                ),
                200,
              );
            }
            if (url == 'http://192.168.1.41:49152/ssrf-dns.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(
                  udn: 'uuid:ssrf-dns',
                  friendlyName: 'SSRF DNS TV',
                  controlUrl: 'http://evil.example.com/upnp/control',
                ),
                200,
              );
            }
            if (url == 'http://192.168.1.42:49152/huge.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(
                  udn: 'uuid:huge-tv',
                  friendlyName: 'Huge $oversizedPadding',
                ),
                200,
              );
            }
            if (url == 'http://192.168.1.50:49152/tv-b.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(udn: 'uuid:tv-b', friendlyName: '小米电视'),
                200,
              );
            }
            if (url == 'http://192.168.1.51:49152/tv-a.xml') {
              return ResponseBody.fromString(
                _mediaRendererXml(udn: 'uuid:tv-a', friendlyName: '小米电视'),
                200,
              );
            }
            return ResponseBody.fromString('', 404);
          });

        final throwingAcquireChannel = _ThrowingAcquireMulticastChannel();
        final service = DlnaDiscoveryService(
          multicastChannel: throwingAcquireChannel,
          dio: dio,
          socketFactory: () async => fakeSocket,
          resendDelay: const Duration(milliseconds: 50),
        );

        final snapshots = <List<DlnaDevice>>[];
        final done = Completer<void>();
        final sub = service
            .discover(timeout: const Duration(milliseconds: 80))
            .listen(snapshots.add, onDone: done.complete);
        addTearDown(sub.cancel);

        await Future<void>.delayed(const Duration(milliseconds: 5));

        // Public IP and DNS hostname LOCATION must be dropped before _dio.get!
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://8.8.8.8:1900/desc.xml\r\n'
          'USN: uuid:public-ip::urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://evil.example.com:1900/desc.xml\r\n'
          'USN: uuid:evil-dns::urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n',
        );
        // Private LAN LOCATIONs with malicious controlURL or >512 KB XML must be rejected after fetch.
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.40:49152/ssrf-ip.xml\r\n'
          'USN: uuid:ssrf-ip\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.41:49152/ssrf-dns.xml\r\n'
          'USN: uuid:ssrf-dns\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.42:49152/huge.xml\r\n'
          'USN: uuid:huge-tv\r\n\r\n',
        );
        // Two valid devices with equal friendlyName emitted in reverse USN order (tv-b then tv-a).
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.50:49152/tv-b.xml\r\n'
          'USN: uuid:tv-b\r\n\r\n',
        );
        fakeSocket.emitSsdpResponse(
          'HTTP/1.1 200 OK\r\n'
          'LOCATION: http://192.168.1.51:49152/tv-a.xml\r\n'
          'USN: uuid:tv-a\r\n\r\n',
        );

        await done.future;

        expect(fetchedUrls, isNot(contains('http://8.8.8.8:1900/desc.xml')));
        expect(
          fetchedUrls,
          isNot(contains('http://evil.example.com:1900/desc.xml')),
        );
        expect(snapshots, isNotEmpty);
        expect(snapshots.last.map((d) => d.usn).toList(), [
          'uuid:tv-a',
          'uuid:tv-b',
        ]);
      },
    );
  });
}

class _ThrowingAcquireMulticastChannel extends AndroidMulticastChannel {
  @override
  Future<void> acquire() async {
    throw StateError('custom acquire failure');
  }

  @override
  Future<void> release() async {}
}
