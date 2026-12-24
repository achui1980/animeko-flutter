import 'dart:io';

import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

class _ForceProxyHttpOverrides extends HttpOverrides {
  _ForceProxyHttpOverrides(this.proxyAuthority);

  final String proxyAuthority;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (_) => 'PROXY $proxyAuthority';
  }
}

void main() {
  group('isPrivateLanHost', () {
    test(
      'allows RFC1918, link-local, loopback, and IPv6 ULA/link-local/loopback addresses',
      () {
        for (final host in const [
          '10.0.0.1',
          '10.255.255.254',
          '172.16.0.1',
          '172.31.255.254',
          '192.168.1.88',
          '169.254.10.20',
          '127.0.0.1',
          '::1',
          '[::1]',
          'fe80::1',
          '[fe80::1%en0]',
          'fc00::1',
          'fd12:3456:789a::1',
          '::ffff:192.168.1.1',
        ]) {
          expect(
            isPrivateLanHost(host),
            isTrue,
            reason: 'Expected $host to be allowed',
          );
        }
      },
    );

    test(
      'rejects public IPs, out-of-range 172.x, unspecified IPs, and DNS hostnames',
      () {
        for (final host in const [
          '',
          '   ',
          '8.8.8.8',
          '1.1.1.1',
          '172.15.255.255',
          '172.32.0.1',
          '0.0.0.0',
          '::',
          '2001:4860:4860::8888',
          '::ffff:8.8.8.8',
          'evil.example.com',
          'localhost',
        ]) {
          expect(
            isPrivateLanHost(host),
            isFalse,
            reason: 'Expected $host to be rejected',
          );
        }
      },
    );
  });

  group('DlnaDevice', () {
    test(
      'equality and hashCode are keyed by avTransportControlUrl and usn',
      () {
        const a = DlnaDevice(
          usn: 'uuid:tv-1',
          friendlyName: '客厅电视',
          manufacturer: 'Xiaomi',
          modelName: 'MiTV',
          locationUrl: 'http://192.168.1.88:49152/description.xml',
          avTransportControlUrl:
              'http://192.168.1.88:49152/upnp/control/rendertransport1',
        );
        const b = DlnaDevice(
          usn: 'uuid:tv-1',
          friendlyName: '客厅电视 (renamed)',
          locationUrl: 'http://192.168.1.88:49152/other.xml',
          avTransportControlUrl:
              'http://192.168.1.88:49152/upnp/control/rendertransport1',
        );
        const c = DlnaDevice(
          usn: 'uuid:tv-2',
          friendlyName: '客厅电视',
          locationUrl: 'http://192.168.1.88:49152/description.xml',
          avTransportControlUrl:
              'http://192.168.1.88:49152/upnp/control/rendertransport1',
        );

        expect(a.serviceType, 'urn:schemas-upnp-org:service:AVTransport:1');
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
      },
    );
  });

  group('DlnaXmlCodec.parseDeviceDescription', () {
    test(
      'extracts metadata and resolves root-relative controlURL against locationUrl',
      () {
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>客厅小米电视</friendlyName>
    <manufacturer>Xiaomi</manufacturer>
    <modelName>MiTV-P1</modelName>
    <UDN>uuid:12345678-abcd-ef00-1122-334455667788</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>/upnp/control/rendercontrol1</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control/rendertransport1</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

        final device = DlnaXmlCodec.parseDeviceDescription(
          xml,
          locationUrl: 'http://192.168.1.88:49152/description.xml',
        );

        expect(device, isNotNull);
        expect(device!.usn, 'uuid:12345678-abcd-ef00-1122-334455667788');
        expect(device.friendlyName, '客厅小米电视');
        expect(device.manufacturer, 'Xiaomi');
        expect(device.modelName, 'MiTV-P1');
        expect(device.locationUrl, 'http://192.168.1.88:49152/description.xml');
        expect(
          device.avTransportControlUrl,
          'http://192.168.1.88:49152/upnp/control/rendertransport1',
        );
        expect(
          device.serviceType,
          'urn:schemas-upnp-org:service:AVTransport:1',
        );
      },
    );

    test(
      'supports AVTransport:2 and resolves relative controlURL without leading slash',
      () {
        const xml = '''<?xml version="1.0"?>
<upnp:root xmlns:upnp="urn:schemas-upnp-org:device-1-0">
  <upnp:device>
    <upnp:friendlyName>书房索尼电视</upnp:friendlyName>
    <upnp:manufacturer>Sony</upnp:manufacturer>
    <upnp:modelName>BRAVIA XR</upnp:modelName>
    <upnp:serviceList>
      <upnp:service>
        <upnp:serviceType>urn:schemas-upnp-org:service:AVTransport:2</upnp:serviceType>
        <upnp:controlURL>MediaRenderer/AVTransport/Control</upnp:controlURL>
      </upnp:service>
    </upnp:serviceList>
  </upnp:device>
</upnp:root>''';

        final device = DlnaXmlCodec.parseDeviceDescription(
          xml,
          locationUrl: 'http://192.168.1.88:49152/dmr/description.xml',
          fallbackUsn: 'uuid:sony-bravia',
        );

        expect(device, isNotNull);
        expect(device!.usn, 'uuid:sony-bravia');
        expect(device.friendlyName, '书房索尼电视');
        expect(
          device.serviceType,
          'urn:schemas-upnp-org:service:AVTransport:2',
        );
        expect(
          device.avTransportControlUrl,
          'http://192.168.1.88:49152/dmr/MediaRenderer/AVTransport/Control',
        );
      },
    );

    test('resolves controlURL against URLBase when present and valid', () {
      const xml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <URLBase>http://192.168.1.88:55000/base/</URLBase>
  <device>
    <friendlyName>卧室投影仪</friendlyName>
    <UDN>uuid:xgimi-01</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>AVTransport/action</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

      final device = DlnaXmlCodec.parseDeviceDescription(
        xml,
        locationUrl: 'http://192.168.1.88:49152/description.xml',
      );

      expect(device, isNotNull);
      expect(
        device!.avTransportControlUrl,
        'http://192.168.1.88:55000/base/AVTransport/action',
      );
    });

    test(
      'extracts embedded MediaRenderer from deviceList and ignores blank URLBase',
      () {
        const xml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <URLBase>   </URLBase>
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>
    <friendlyName>NAS Media Hub</friendlyName>
    <manufacturer>Synology</manufacturer>
    <UDN>uuid:hub-root</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
        <controlURL>/cds/control</controlURL>
      </service>
    </serviceList>
    <deviceList>
      <device>
        <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
        <friendlyName>NAS Renderer</friendlyName>
        <UDN>uuid:hub-renderer</UDN>
        <serviceList>
          <service>
            <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
            <controlURL>/dmr/avtransport</controlURL>
          </service>
        </serviceList>
      </device>
    </deviceList>
  </device>
</root>''';

        final device = DlnaXmlCodec.parseDeviceDescription(
          xml,
          locationUrl: 'http://192.168.1.50:5000/desc.xml',
        );

        expect(device, isNotNull);
        expect(device!.usn, 'uuid:hub-renderer');
        expect(device.friendlyName, 'NAS Renderer');
        expect(device.manufacturer, 'Synology');
        expect(
          device.avTransportControlUrl,
          'http://192.168.1.50:5000/dmr/avtransport',
        );
      },
    );

    test(
      'returns null for malformed XML, non-renderer router IGD XML, or non-http schemes',
      () {
        const routerIgdXml = '''<?xml version="1.0"?>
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

        expect(
          DlnaXmlCodec.parseDeviceDescription(
            '<root><broken>',
            locationUrl: 'http://192.168.1.88:49152/description.xml',
          ),
          isNull,
        );
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            routerIgdXml,
            locationUrl: 'http://192.168.1.1:5000/igd.xml',
          ),
          isNull,
        );
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            '''<root><device><friendlyName>Bad</friendlyName><serviceList><service>
            <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
            <controlURL>ftp://192.168.1.88/control</controlURL>
            </service></serviceList></device></root>''',
            locationUrl: 'http://192.168.1.88:49152/description.xml',
          ),
          isNull,
        );
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            '''<root><device><friendlyName>Bad</friendlyName><serviceList><service>
            <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
            <controlURL>/control</controlURL>
            </service></serviceList></device></root>''',
            locationUrl: 'ftp://192.168.1.88:49152/description.xml',
          ),
          isNull,
        );
      },
    );

    test(
      'rejects public IP / external hostname locationUrl or controlURL and > 512 KB XML',
      () {
        const validXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>TV</friendlyName>
    <UDN>uuid:tv-1</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';

        // Public IP and DNS hostname locationUrl rejected.
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            validXml,
            locationUrl: 'http://8.8.8.8:49152/description.xml',
          ),
          isNull,
        );
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            validXml,
            locationUrl: 'http://evil.example.com/description.xml',
          ),
          isNull,
        );

        // Public IP and DNS hostname controlURL / URLBase rejected.
        expect(
          DlnaXmlCodec.parseDeviceDescription('''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>SSRF TV</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>http://8.8.8.8:80/upnp/control</controlURL>
      </service>
    </serviceList>
  </device>
</root>''', locationUrl: 'http://192.168.1.88:49152/description.xml'),
          isNull,
        );
        expect(
          DlnaXmlCodec.parseDeviceDescription('''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <URLBase>http://evil.example.com:8080/</URLBase>
  <device>
    <friendlyName>SSRF TV</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control</controlURL>
      </service>
    </serviceList>
  </device>
</root>''', locationUrl: 'http://192.168.1.88:49152/description.xml'),
          isNull,
        );

        // Oversized (> 512 KB) XML rejected.
        final padding = 'A' * (512 * 1024);
        final oversizedXml =
            '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>TV</friendlyName>
    <modelDescription>$padding</modelDescription>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control</controlURL>
      </service>
    </serviceList>
  </device>
</root>''';
        expect(
          DlnaXmlCodec.parseDeviceDescription(
            oversizedXml,
            locationUrl: 'http://192.168.1.88:49152/description.xml',
          ),
          isNull,
        );
      },
    );
  });

  group('DlnaXmlCodec SOAP builders', () {
    test(
      'buildSetAvTransportUriBody escapes XML special characters in URL and DIDL-Lite metadata',
      () {
        const rawUrl =
            'http://example.com/live.m3u8?token=a&b=1&quote=\'x\'"y"<>';
        const rawTitle = '葬送的芙莉莲 <01> & "ED" \'OST\'';

        final body = DlnaXmlCodec.buildSetAvTransportUriBody(
          serviceType: 'urn:schemas-upnp-org:service:AVTransport:1',
          url: rawUrl,
          title: rawTitle,
        );

        final envelopeDoc = XmlDocument.parse(body);
        final actionElement = envelopeDoc.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'SetAVTransportURI');
        expect(
          actionElement.name.namespaceUri,
          'urn:schemas-upnp-org:service:AVTransport:1',
        );

        final currentUri = actionElement.children
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'CurrentURI')
            .innerText;
        expect(currentUri, rawUrl);

        final metaDataXml = actionElement.children
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'CurrentURIMetaData')
            .innerText;
        final didlDoc = XmlDocument.parse(metaDataXml);

        final dcTitle = didlDoc.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'title')
            .innerText;
        final upnpClass = didlDoc.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'class')
            .innerText;
        final resElement = didlDoc.descendants
            .whereType<XmlElement>()
            .firstWhere((e) => e.name.local == 'res');

        expect(dcTitle, rawTitle);
        expect(upnpClass, 'object.item.videoItem');
        expect(resElement.innerText, rawUrl);

        final emptyMetaBody = DlnaXmlCodec.buildSetAvTransportUriBody(
          serviceType: 'urn:schemas-upnp-org:service:AVTransport:1',
          url: rawUrl,
          title: rawTitle,
          includeMetadata: false,
        );
        expect(
          emptyMetaBody,
          contains('<CurrentURIMetaData></CurrentURIMetaData>'),
        );
      },
    );

    test(
      'builds valid SOAP envelopes for Play, Pause, Seek, Stop, and queries',
      () {
        const serviceType = 'urn:schemas-upnp-org:service:AVTransport:1';

        final playDoc = XmlDocument.parse(
          DlnaXmlCodec.buildPlayBody(serviceType: serviceType),
        );
        expect(
          playDoc.descendants.whereType<XmlElement>().any(
            (e) => e.name.local == 'Play',
          ),
          isTrue,
        );
        expect(
          playDoc.descendants
              .whereType<XmlElement>()
              .firstWhere((e) => e.name.local == 'Speed')
              .innerText,
          '1',
        );

        final pauseDoc = XmlDocument.parse(
          DlnaXmlCodec.buildPauseBody(serviceType: serviceType),
        );
        expect(
          pauseDoc.descendants.whereType<XmlElement>().any(
            (e) => e.name.local == 'Pause',
          ),
          isTrue,
        );

        final seekDoc = XmlDocument.parse(
          DlnaXmlCodec.buildSeekBody(
            serviceType: serviceType,
            positionMs: 90000,
          ),
        );
        expect(
          seekDoc.descendants
              .whereType<XmlElement>()
              .firstWhere((e) => e.name.local == 'Unit')
              .innerText,
          'REL_TIME',
        );
        expect(
          seekDoc.descendants
              .whereType<XmlElement>()
              .firstWhere((e) => e.name.local == 'Target')
              .innerText,
          '00:01:30',
        );

        final stopDoc = XmlDocument.parse(
          DlnaXmlCodec.buildStopBody(serviceType: serviceType),
        );
        expect(
          stopDoc.descendants.whereType<XmlElement>().any(
            (e) => e.name.local == 'Stop',
          ),
          isTrue,
        );

        final posDoc = XmlDocument.parse(
          DlnaXmlCodec.buildGetPositionInfoBody(serviceType: serviceType),
        );
        expect(
          posDoc.descendants.whereType<XmlElement>().any(
            (e) => e.name.local == 'GetPositionInfo',
          ),
          isTrue,
        );

        final transportDoc = XmlDocument.parse(
          DlnaXmlCodec.buildGetTransportInfoBody(serviceType: serviceType),
        );
        expect(
          transportDoc.descendants.whereType<XmlElement>().any(
            (e) => e.name.local == 'GetTransportInfo',
          ),
          isTrue,
        );
      },
    );
  });

  group('DlnaXmlCodec time formatting & parsing', () {
    test(
      'formatRelTime and parseRelTimeMs handle standard and edge values',
      () {
        expect(DlnaXmlCodec.formatRelTime(0), '00:00:00');
        expect(DlnaXmlCodec.formatRelTime(90000), '00:01:30');
        expect(DlnaXmlCodec.formatRelTime(5432100), '01:30:32');
        expect(DlnaXmlCodec.formatRelTime(-1000), '00:00:00');

        expect(DlnaXmlCodec.parseRelTimeMs('00:00:00'), 0);
        expect(DlnaXmlCodec.parseRelTimeMs('00:01:30'), 90000);
        expect(DlnaXmlCodec.parseRelTimeMs('01:30:32'), 5432000);
        expect(DlnaXmlCodec.parseRelTimeMs('00:02:05.450'), 125450);
        expect(DlnaXmlCodec.parseRelTimeMs('NOT_IMPLEMENTED'), 0);
        expect(DlnaXmlCodec.parseRelTimeMs('-00:00:01'), 0);
        expect(DlnaXmlCodec.parseRelTimeMs(''), 0);
      },
    );
  });

  group('DlnaXmlCodec SOAP response parsers', () {
    test('parsePositionInfo extracts RelTime and TrackDuration', () {
      const responseXml = '''<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">
      <Track>1</Track>
      <TrackDuration>00:24:00</TrackDuration>
      <RelTime>00:01:35.500</RelTime>
    </u:GetPositionInfoResponse>
  </s:Body>
</s:Envelope>''';

      final info = DlnaXmlCodec.parsePositionInfo(responseXml);
      expect(info.relTimeMs, 95500);
      expect(info.trackDurationMs, 1440000);

      expect(
        DlnaXmlCodec.parsePositionInfo('<broken'),
        const DlnaPositionInfo(relTimeMs: 0, trackDurationMs: 0),
      );
    });

    test('parseTransportState maps standard UPnP transport states', () {
      String wrapState(String state) =>
          '''<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:GetTransportInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">
      <CurrentTransportState>$state</CurrentTransportState>
      <CurrentTransportStatus>OK</CurrentTransportStatus>
      <CurrentSpeed>1</CurrentSpeed>
    </u:GetTransportInfoResponse>
  </s:Body>
</s:Envelope>''';

      expect(
        DlnaXmlCodec.parseTransportState(wrapState('PLAYING')),
        DlnaTransportState.playing,
      );
      expect(
        DlnaXmlCodec.parseTransportState(wrapState('PAUSED_PLAYBACK')),
        DlnaTransportState.paused,
      );
      expect(
        DlnaXmlCodec.parseTransportState(wrapState('STOPPED')),
        DlnaTransportState.stopped,
      );
      expect(
        DlnaXmlCodec.parseTransportState(wrapState('TRANSITIONING')),
        DlnaTransportState.transitioning,
      );
      expect(
        DlnaXmlCodec.parseTransportState(wrapState('NO_MEDIA_PRESENT')),
        DlnaTransportState.noMediaPresent,
      );
      expect(
        DlnaXmlCodec.parseTransportState(wrapState('CUSTOM_VENDOR_STATE')),
        DlnaTransportState.other,
      );
    });
  });

  group('createDirectLanDio', () {
    test(
      'uses IOHttpClientAdapter with DIRECT proxy override and plain response',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) {
          request.response
            ..statusCode = 200
            ..write('ok')
            ..close();
        });

        var proxyHitCount = 0;
        final fakeProxy = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => fakeProxy.close(force: true));
        fakeProxy.listen((request) {
          proxyHitCount++;
          request.response
            ..statusCode = 502
            ..close();
        });

        final previousOverrides = HttpOverrides.current;
        // Force every HttpClient to use fakeProxy unless overridden with DIRECT.
        HttpOverrides.global = _ForceProxyHttpOverrides(
          '${fakeProxy.address.address}:${fakeProxy.port}',
        );
        addTearDown(() {
          HttpOverrides.global = previousOverrides;
        });

        final dio = createDirectLanDio(timeout: const Duration(seconds: 2));
        expect(dio.httpClientAdapter, isA<IOHttpClientAdapter>());
        expect(dio.options.connectTimeout, const Duration(seconds: 2));
        expect(dio.options.sendTimeout, const Duration(seconds: 2));
        expect(dio.options.receiveTimeout, const Duration(seconds: 2));
        expect(dio.options.responseType, ResponseType.plain);

        final res = await dio.get<String>(
          'http://${server.address.address}:${server.port}/ping',
        );
        expect(res.data, 'ok');
        expect(proxyHitCount, 0);
      },
    );
  });
}
