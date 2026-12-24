import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:xml/xml.dart';

/// Returns `true` only when [host] is a literal private/loopback/link-local
/// IPv4 or IPv6 address suitable for direct LAN UPnP/DLNA communication.
///
/// Rejects public IP addresses and non-IP DNS hostnames so SSDP datagrams or
/// UPnP `<controlURL>` redirects cannot abuse the proxy-bypassing `DIRECT`
/// HTTP client to probe external hosts.
bool isPrivateLanHost(String host) {
  var normalized = host.trim();
  if (normalized.isEmpty) return false;
  if (normalized.startsWith('[') && normalized.endsWith(']')) {
    normalized = normalized.substring(1, normalized.length - 1);
  }
  if (normalized.contains(':')) {
    final zoneIndex = normalized.indexOf('%');
    if (zoneIndex > 0) {
      normalized = normalized.substring(0, zoneIndex);
    }
  }

  final address = InternetAddress.tryParse(normalized);
  if (address == null) return false;

  final raw = address.rawAddress;
  if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
    return _isPrivateIpv4Bytes(raw[0], raw[1]);
  }

  if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
    final isIpv4Mapped =
        raw[0] == 0 &&
        raw[1] == 0 &&
        raw[2] == 0 &&
        raw[3] == 0 &&
        raw[4] == 0 &&
        raw[5] == 0 &&
        raw[6] == 0 &&
        raw[7] == 0 &&
        raw[8] == 0 &&
        raw[9] == 0 &&
        raw[10] == 0xff &&
        raw[11] == 0xff;
    if (isIpv4Mapped) {
      return _isPrivateIpv4Bytes(raw[12], raw[13]);
    }
    if (address.isLoopback || address.isLinkLocal) return true;
    // Unique Local Address (fc00::/7 -> fc00::..fdff::).
    if ((raw[0] & 0xfe) == 0xfc) return true;
    return false;
  }

  return false;
}

bool _isPrivateIpv4Bytes(int b0, int b1) {
  // 10.0.0.0/8
  if (b0 == 10) return true;
  // 172.16.0.0/12 (172.16.x.x - 172.31.x.x)
  if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
  // 192.168.0.0/16
  if (b0 == 192 && b1 == 168) return true;
  // 169.254.0.0/16 (link-local)
  if (b0 == 169 && b1 == 254) return true;
  // 127.0.0.0/8 (loopback)
  if (b0 == 127) return true;
  return false;
}

/// Immutable representation of a discovered UPnP/DLNA MediaRenderer on the LAN.
class DlnaDevice {
  const DlnaDevice({
    required this.usn,
    required this.friendlyName,
    this.manufacturer,
    this.modelName,
    required this.locationUrl,
    required this.avTransportControlUrl,
    this.serviceType = 'urn:schemas-upnp-org:service:AVTransport:1',
  });

  final String usn;
  final String friendlyName;
  final String? manufacturer;
  final String? modelName;
  final String locationUrl;
  final String avTransportControlUrl;
  final String serviceType;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DlnaDevice &&
          runtimeType == other.runtimeType &&
          avTransportControlUrl == other.avTransportControlUrl &&
          usn == other.usn;

  @override
  int get hashCode => Object.hash(avTransportControlUrl, usn);

  @override
  String toString() =>
      'DlnaDevice(friendlyName: $friendlyName, usn: $usn, avTransportControlUrl: $avTransportControlUrl)';
}

/// Playback position and duration reported by UPnP `GetPositionInfo`.
class DlnaPositionInfo {
  const DlnaPositionInfo({
    required this.relTimeMs,
    required this.trackDurationMs,
  });

  final int relTimeMs;
  final int trackDurationMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DlnaPositionInfo &&
          runtimeType == other.runtimeType &&
          relTimeMs == other.relTimeMs &&
          trackDurationMs == other.trackDurationMs;

  @override
  int get hashCode => Object.hash(relTimeMs, trackDurationMs);

  @override
  String toString() =>
      'DlnaPositionInfo(relTimeMs: $relTimeMs, trackDurationMs: $trackDurationMs)';
}

/// Transport state reported by UPnP `GetTransportInfo`.
enum DlnaTransportState {
  playing,
  paused,
  stopped,
  transitioning,
  noMediaPresent,
  other,
}

/// Pure-Dart UPnP Device Description, DIDL-Lite, and SOAP XML codec.
class DlnaXmlCodec {
  const DlnaXmlCodec._();

  /// Maximum allowed UTF-8 size (512 KB) for a UPnP device description XML.
  static const int maxDescriptionXmlBytes = 512 * 1024;

  static const _avTransportServicePrefix =
      'urn:schemas-upnp-org:service:AVTransport:';

  static final _relTimePattern = RegExp(r'^(\d+):(\d+):(\d+)(?:\.(\d+))?$');

  /// Parses a UPnP device description XML document and extracts the first
  /// `<device>` exposing an `AVTransport` service, or returns `null` if the
  /// XML exceeds [maxDescriptionXmlBytes], is malformed, lacks `AVTransport`,
  /// or uses non-HTTP(S) / non-private-LAN URLs.
  static DlnaDevice? parseDeviceDescription(
    String xml, {
    required String locationUrl,
    String? fallbackUsn,
  }) {
    if (xml.length > maxDescriptionXmlBytes ||
        utf8.encode(xml).length > maxDescriptionXmlBytes) {
      return null;
    }

    final trimmedLocation = locationUrl.trim();
    final locationUri = Uri.tryParse(trimmedLocation);
    if (locationUri == null ||
        !_isHttpOrHttpsUri(locationUri) ||
        !isPrivateLanHost(locationUri.host)) {
      return null;
    }

    final XmlDocument document;
    try {
      document = XmlDocument.parse(xml);
    } catch (_) {
      return null;
    }

    final rootElement = document.rootElement;
    final urlBaseText = _directChildText(rootElement, 'URLBase');
    Uri baseUri = locationUri;
    if (urlBaseText != null && urlBaseText.isNotEmpty) {
      final parsedBase = Uri.tryParse(urlBaseText);
      if (parsedBase != null && _isHttpOrHttpsUri(parsedBase)) {
        baseUri = parsedBase;
      }
    }

    final devices = rootElement.descendants.whereType<XmlElement>().where(
      (element) => element.name.local == 'device',
    );
    String? rootFriendlyName;
    String? rootManufacturer;
    String? rootModelName;
    String? rootUdn;

    for (final deviceElement in devices) {
      final friendlyName = _directChildText(deviceElement, 'friendlyName');
      final manufacturer = _directChildText(deviceElement, 'manufacturer');
      final modelName = _directChildText(deviceElement, 'modelName');
      final udn = _directChildText(deviceElement, 'UDN');

      rootFriendlyName ??= _nonEmpty(friendlyName);
      rootManufacturer ??= _nonEmpty(manufacturer);
      rootModelName ??= _nonEmpty(modelName);
      rootUdn ??= _nonEmpty(udn);

      final serviceList = _directChild(deviceElement, 'serviceList');
      if (serviceList == null) continue;

      for (final service in _directChildren(serviceList, 'service')) {
        final serviceType = _directChildText(service, 'serviceType');
        final rawControlUrl = _directChildText(service, 'controlURL');
        if (serviceType == null ||
            !serviceType.startsWith(_avTransportServicePrefix) ||
            rawControlUrl == null ||
            rawControlUrl.isEmpty) {
          continue;
        }

        Uri resolvedControlUri;
        try {
          resolvedControlUri = baseUri.resolve(rawControlUrl);
        } catch (_) {
          continue;
        }
        if (!_isHttpOrHttpsUri(resolvedControlUri) ||
            !isPrivateLanHost(resolvedControlUri.host)) {
          continue;
        }

        final resolvedControlUrl = resolvedControlUri.toString();
        final resolvedModelName = _nonEmpty(modelName) ?? rootModelName;
        final resolvedFriendlyName =
            _nonEmpty(friendlyName) ??
            rootFriendlyName ??
            resolvedModelName ??
            locationUri.host;
        final resolvedUsn =
            _nonEmpty(udn) ??
            rootUdn ??
            _nonEmpty(fallbackUsn?.trim()) ??
            resolvedControlUrl;

        return DlnaDevice(
          usn: resolvedUsn,
          friendlyName: resolvedFriendlyName,
          manufacturer: _nonEmpty(manufacturer) ?? rootManufacturer,
          modelName: resolvedModelName,
          locationUrl: trimmedLocation,
          avTransportControlUrl: resolvedControlUrl,
          serviceType: serviceType,
        );
      }
    }

    return null;
  }

  /// Wraps [innerXml] inside a standard UPnP SOAP 1.1 `<s:Envelope>`.
  static String buildSoapEnvelope({
    required String serviceType,
    required String action,
    required String innerXml,
  }) {
    final escapedServiceType = _escapeXml(serviceType);
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body>'
        '<u:$action xmlns:u="$escapedServiceType">'
        '$innerXml'
        '</u:$action>'
        '</s:Body>'
        '</s:Envelope>';
  }

  /// Builds a `SetAVTransportURI` SOAP envelope with properly escaped URL and
  /// nested DIDL-Lite `object.item.videoItem` metadata (or empty
  /// `<CurrentURIMetaData></CurrentURIMetaData>` when [includeMetadata] is
  /// `false`).
  static String buildSetAvTransportUriBody({
    required String serviceType,
    required String url,
    String title = '',
    bool includeMetadata = true,
  }) {
    final escapedUrl = _escapeXml(url);
    final escapedDidl = includeMetadata
        ? _escapeXml(_buildDidlLiteXml(url: url, title: title))
        : '';
    return buildSoapEnvelope(
      serviceType: serviceType,
      action: 'SetAVTransportURI',
      innerXml:
          '<InstanceID>0</InstanceID>'
          '<CurrentURI>$escapedUrl</CurrentURI>'
          '<CurrentURIMetaData>$escapedDidl</CurrentURIMetaData>',
    );
  }

  static String buildPlayBody({required String serviceType}) =>
      buildSoapEnvelope(
        serviceType: serviceType,
        action: 'Play',
        innerXml: '<InstanceID>0</InstanceID><Speed>1</Speed>',
      );

  static String buildPauseBody({required String serviceType}) =>
      buildSoapEnvelope(
        serviceType: serviceType,
        action: 'Pause',
        innerXml: '<InstanceID>0</InstanceID>',
      );

  static String buildSeekBody({
    required String serviceType,
    required int positionMs,
  }) => buildSoapEnvelope(
    serviceType: serviceType,
    action: 'Seek',
    innerXml:
        '<InstanceID>0</InstanceID>'
        '<Unit>REL_TIME</Unit>'
        '<Target>${formatRelTime(positionMs)}</Target>',
  );

  static String buildStopBody({required String serviceType}) =>
      buildSoapEnvelope(
        serviceType: serviceType,
        action: 'Stop',
        innerXml: '<InstanceID>0</InstanceID>',
      );

  static String buildGetPositionInfoBody({required String serviceType}) =>
      buildSoapEnvelope(
        serviceType: serviceType,
        action: 'GetPositionInfo',
        innerXml: '<InstanceID>0</InstanceID>',
      );

  static String buildGetTransportInfoBody({required String serviceType}) =>
      buildSoapEnvelope(
        serviceType: serviceType,
        action: 'GetTransportInfo',
        innerXml: '<InstanceID>0</InstanceID>',
      );

  /// Parses `RelTime` and `TrackDuration` from a `GetPositionInfoResponse` XML.
  static DlnaPositionInfo parsePositionInfo(String xml) {
    try {
      final document = XmlDocument.parse(xml);
      String relTimeRaw = '';
      String trackDurationRaw = '';
      for (final element in document.descendants.whereType<XmlElement>()) {
        final local = element.name.local.toLowerCase();
        if (local == 'reltime' && relTimeRaw.isEmpty) {
          relTimeRaw = element.innerText;
        } else if (local == 'trackduration' && trackDurationRaw.isEmpty) {
          trackDurationRaw = element.innerText;
        }
      }
      return DlnaPositionInfo(
        relTimeMs: parseRelTimeMs(relTimeRaw),
        trackDurationMs: parseRelTimeMs(trackDurationRaw),
      );
    } catch (_) {
      return const DlnaPositionInfo(relTimeMs: 0, trackDurationMs: 0);
    }
  }

  /// Parses `CurrentTransportState` from a `GetTransportInfoResponse` XML.
  static DlnaTransportState parseTransportState(String xml) {
    try {
      final document = XmlDocument.parse(xml);
      for (final element in document.descendants.whereType<XmlElement>()) {
        if (element.name.local.toLowerCase() == 'currenttransportstate') {
          final state = element.innerText.trim().toUpperCase();
          return switch (state) {
            'PLAYING' => DlnaTransportState.playing,
            'PAUSED_PLAYBACK' ||
            'PAUSED' ||
            'PAUSED_RECORDING' => DlnaTransportState.paused,
            'STOPPED' => DlnaTransportState.stopped,
            'TRANSITIONING' => DlnaTransportState.transitioning,
            'NO_MEDIA_PRESENT' => DlnaTransportState.noMediaPresent,
            _ => DlnaTransportState.other,
          };
        }
      }
      return DlnaTransportState.other;
    } catch (_) {
      return DlnaTransportState.other;
    }
  }

  /// Formats milliseconds into UPnP `HH:MM:SS`, clamping negative values to 0.
  static String formatRelTime(int positionMs) {
    final clampedMs = positionMs < 0 ? 0 : positionMs;
    final totalSeconds = clampedMs ~/ 1000;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final hh = hours.toString().padLeft(2, '0');
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  /// Parses UPnP `H+:MM:SS(.frac)` into milliseconds, returning `0` for
  /// `NOT_IMPLEMENTED`, negative values, or malformed input.
  static int parseRelTimeMs(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final match = _relTimePattern.firstMatch(trimmed);
    if (match == null) return 0;

    final hours = int.tryParse(match.group(1)!);
    final minutes = int.tryParse(match.group(2)!);
    final seconds = int.tryParse(match.group(3)!);
    if (hours == null || minutes == null || seconds == null) return 0;

    var fracMs = 0;
    final fracStr = match.group(4);
    if (fracStr != null && fracStr.isNotEmpty) {
      final padded = fracStr.padRight(3, '0').substring(0, 3);
      fracMs = int.tryParse(padded) ?? 0;
    }

    return ((hours * 3600) + (minutes * 60) + seconds) * 1000 + fracMs;
  }

  static String _buildDidlLiteXml({
    required String url,
    required String title,
  }) {
    final mimeType = _inferMimeType(url);
    final escapedTitle = _escapeXml(title);
    final escapedUrl = _escapeXml(url);
    return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        '<item id="0" parentID="-1" restricted="1">'
        '<dc:title>$escapedTitle</dc:title>'
        '<upnp:class>object.item.videoItem</upnp:class>'
        '<res protocolInfo="http-get:*:$mimeType:*">$escapedUrl</res>'
        '</item>'
        '</DIDL-Lite>';
  }

  static String _inferMimeType(String url) {
    final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
    if (path.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (path.endsWith('.mp4')) return 'video/mp4';
    if (path.endsWith('.mkv')) return 'video/x-matroska';
    if (path.endsWith('.ts')) return 'video/mp2t';
    return 'video/*';
  }

  static String _escapeXml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static bool _isHttpOrHttpsUri(Uri uri) {
    if (!uri.hasScheme || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  static XmlElement? _directChild(XmlElement parent, String localName) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) return child;
    }
    return null;
  }

  static Iterable<XmlElement> _directChildren(
    XmlElement parent,
    String localName,
  ) sync* {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) yield child;
    }
  }

  static String? _directChildText(XmlElement parent, String localName) =>
      _directChild(parent, localName)?.innerText.trim();

  static String? _nonEmpty(String? value) =>
      (value != null && value.isNotEmpty) ? value : null;
}

/// Creates a [Dio] instance for LAN UPnP/DLNA traffic that bypasses any
/// process-wide HTTP proxy (`HttpOverrides.global`) via `'DIRECT'`.
Dio createDirectLanDio({Duration timeout = const Duration(seconds: 5)}) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: timeout,
      sendTimeout: timeout,
      receiveTimeout: timeout,
      responseType: ResponseType.plain,
    ),
  );
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = (_) => 'DIRECT',
  );
  return dio;
}
