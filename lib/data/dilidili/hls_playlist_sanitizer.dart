import 'dart:io';

import 'package:dio/dio.dart';

/// Best-effort normalization of VOD playlists. Never treats a plain URL as HLS.
class HlsPlaylistSanitizer {
  HlsPlaylistSanitizer(this.dio);
  final Dio dio;

  Future<String> prepare(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.toLowerCase().endsWith('.m3u8')) return url;
    try {
      var current = uri;
      final visited = <Uri>{};
      for (var depth = 0; depth < 5; depth++) {
        if (!visited.add(current)) return url;
        final response = await dio.get<String>(
          current.toString(),
          options: Options(
            responseType: ResponseType.plain,
            headers: const {'Referer': 'https://dilidili.io/'},
          ),
        );
        final body = response.data ?? '';
        if (!body.trimLeft().startsWith('#EXTM3U')) return url;
        final base = response.realUri.hasScheme ? response.realUri : current;
        final lines = body.split('\n');
        final master = lines.indexWhere(
          (line) => line.trim().startsWith('#EXT-X-STREAM-INF:'),
        );
        if (master >= 0) {
          final variant = lines
              .skip(master + 1)
              .map((s) => s.trim())
              .firstWhere(
                (s) => s.isNotEmpty && !s.startsWith('#'),
                orElse: () => '',
              );
          if (variant.isEmpty) return url;
          current = base.resolve(variant);
          continue;
        }
        final directory = Directory(
          '${Directory.systemTemp.path}/animeko_hls_cache',
        );
        await directory.create(recursive: true);
        var hash = 0xcbf29ce484222325;
        for (final byte in url.codeUnits) {
          hash = ((hash ^ byte) * 0x100000001b3) & 0x7fffffffffffffff;
        }
        final file = File(
          '${directory.path}/dilidili_${hash.toRadixString(16)}.m3u8',
        );
        await file.writeAsString(sanitize(body, base), flush: true);
        return file.uri.toString();
      }
    } catch (_) {
      // Playlist fetch and cache failures must not hide a playable original.
    }
    return url;
  }

  static String sanitize(String playlist, Uri baseUri) {
    final lines = playlist.replaceAll('\r\n', '\n').split('\n');
    if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF:'))) {
      return lines.map((line) => _resolveLine(line, baseUri)).join('\n');
    }
    // Implicit AES-128 IVs use media sequence numbers. Removing any segment
    // changes those numbers, making subsequent encrypted content undecodable.
    final implicitIv = lines.any(
      (line) =>
          line.startsWith('#EXT-X-KEY:') &&
          line.contains('METHOD=AES-128') &&
          !RegExp(r'(?:^|,)\s*IV=').hasMatch(line),
    );
    if (implicitIv) {
      return lines.map((line) => _resolveLine(line, baseUri)).join('\n');
    }
    final blocks = <List<String>>[[]];
    for (final line in lines) {
      if (line.trim() == '#EXT-X-DISCONTINUITY') {
        blocks.add([]);
      } else {
        blocks.last.add(line);
      }
    }
    String group(String line) {
      final uri = baseUri.resolve(line.trim());
      final path = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      return '${uri.host}/${path.length > 1 ? path.first : ''}';
    }

    bool segment(String line) =>
        line.trim().isNotEmpty && !line.trim().startsWith('#');
    final counts = <String, int>{};
    for (final line in lines.where(segment)) {
      final key = group(line);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final dominant = sorted.isEmpty ? null : sorted.first;
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    final out = <String>[];
    var keptBlocks = 0;
    String? pendingKey;
    String? pendingMap;
    for (final block in blocks) {
      final segments = block.where(segment).toList();
      final remove =
          blocks.length > 1 &&
          dominant != null &&
          dominant.value * 2 > total &&
          segments.isNotEmpty &&
          segments.every((line) => group(line) != dominant.key);
      if (remove) {
        for (final line in block) {
          if (line.startsWith('#EXT-X-KEY:')) {
            pendingKey = _resolveLine(line, baseUri);
          }
          if (line.startsWith('#EXT-X-MAP:')) {
            pendingMap = _resolveLine(line, baseUri);
          }
        }
        // Keep global playlist headers even when the first block is an ad.
        if (keptBlocks == 0) {
          out.addAll(
            block.where(
              (line) =>
                  line.startsWith('#EXTM3U') ||
                  line.startsWith('#EXT-X-VERSION:') ||
                  line.startsWith('#EXT-X-TARGETDURATION:') ||
                  line.startsWith('#EXT-X-MEDIA-SEQUENCE:') ||
                  line.startsWith('#EXT-X-PLAYLIST-TYPE:'),
            ),
          );
        }
        continue;
      }
      if (keptBlocks > 0) out.add('#EXT-X-DISCONTINUITY');
      if (pendingKey != null) out.add(pendingKey);
      if (pendingMap != null) out.add(pendingMap);
      pendingKey = null;
      pendingMap = null;
      out.addAll(block.map((line) => _resolveLine(line, baseUri)));
      keptBlocks++;
    }
    return out.join('\n');
  }

  static String _resolveLine(String line, Uri base) {
    final trimmed = line.trim();
    if (trimmed.startsWith('#EXT-X-KEY:') ||
        trimmed.startsWith('#EXT-X-MAP:')) {
      return line.replaceAllMapped(
        RegExp(r'URI="([^"]*)"'),
        (m) => 'URI="${base.resolve(m[1]!)}"',
      );
    }
    if (trimmed.isNotEmpty && !trimmed.startsWith('#')) {
      return base.resolve(trimmed).toString();
    }
    return line;
  }
}
