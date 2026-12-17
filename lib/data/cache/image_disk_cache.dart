import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'image_disk_cache.g.dart';

/// Disk-backed cache for anime cover images under
/// `<tempDir>/animeko_image_cache`, keyed by a deterministic 64-bit FNV-1a
/// hash of the image URL.
class ImageDiskCache {
  ImageDiskCache({Dio? dio, Future<Directory> Function()? tempDirProvider})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              responseType: ResponseType.bytes,
            ),
          ),
      _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  static const _cacheSubdir = 'animeko_image_cache';
  // 0xcbf29ce484222325 in 64-bit two's complement.
  static const int _fnvOffsetBasis = -3750763034362895579;
  static const int _fnvPrime = 0x100000001b3;

  final Dio _dio;
  final Future<Directory> Function() _tempDirProvider;
  final Map<String, Future<Uint8List?>> _inFlight = {};

  /// Deterministic 16-hex-digit FNV-1a filename for [url].
  static String cacheFileNameForUrl(String url) {
    var hash = _fnvOffsetBasis;
    for (final byte in utf8.encode(url)) {
      hash ^= byte;
      hash *= _fnvPrime;
    }
    final hi = ((hash >>> 32) & 0xffffffff).toRadixString(16).padLeft(8, '0');
    final lo = (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return '$hi$lo.img';
  }

  Future<Directory?> _resolveCacheDir({required bool create}) async {
    try {
      final base = await _tempDirProvider();
      final dir = Directory(p.join(base.path, _cacheSubdir));
      if (create && !await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Returns cached image bytes for [url], fetching and persisting on a miss.
  /// Returns `null` if [url] is invalid or fetching fails.
  Future<Uint8List?> getOrFetch(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty ||
        (!trimmed.startsWith('http://') && !trimmed.startsWith('https://'))) {
      return Future.value(null);
    }

    final existing = _inFlight[trimmed];
    if (existing != null) return existing;

    final future = _loadOrDownload(trimmed).whenComplete(() {
      _inFlight.remove(trimmed);
    });
    _inFlight[trimmed] = future;
    return future;
  }

  Future<Uint8List?> _loadOrDownload(String url) async {
    final fileName = cacheFileNameForUrl(url);
    final dir = await _resolveCacheDir(create: true);
    File? targetFile;
    if (dir != null) {
      targetFile = File(p.join(dir.path, fileName));
      try {
        if (await targetFile.exists()) {
          final bytes = await targetFile.readAsBytes();
          if (bytes.isNotEmpty) {
            return bytes;
          }
        }
      } catch (_) {
        // Fall through to network fetch if reading stale/corrupt file fails.
      }
    }

    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final raw = response.data;
      if (raw == null || raw.isEmpty) return null;

      final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
      if (targetFile != null) {
        await _writeAtomically(targetFile, bytes);
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeAtomically(File targetFile, Uint8List bytes) async {
    final tempFile = File(
      '${targetFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      await tempFile.rename(targetFile.path);
    } catch (_) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Total size in bytes of all cached cover files on disk.
  Future<int> getCacheSizeBytes() async {
    final dir = await _resolveCacheDir(create: false);
    if (dir == null) return 0;
    try {
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && !entity.path.endsWith('.tmp')) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Deletes all cached cover files on disk.
  Future<void> clear() async {
    final dir = await _resolveCacheDir(create: false);
    if (dir == null) return;
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}

@Riverpod(keepAlive: true)
ImageDiskCache imageDiskCache(Ref ref) => ImageDiskCache();
