import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../settings/playback_preferences_storage.dart';

part 'anime4k_shader_manager.g.dart';

@Riverpod(keepAlive: true)
Anime4kShaderManager anime4kShaderManager(Ref ref) {
  return Anime4kShaderManager();
}

/// Manages bundled `bloc97/Anime4K` GLSL shader extraction and live mpv
/// shader/subtitle property application.
class Anime4kShaderManager {
  Anime4kShaderManager({
    AssetBundle? assetBundle,
    Future<Directory> Function()? getTargetDirectory,
    bool? isWindows,
  }) : _assetBundle = assetBundle ?? rootBundle,
       _getTargetDirectory = getTargetDirectory ?? _defaultTargetDirectory,
       _isWindows = isWindows;

  static const String assetPrefix = 'assets/shaders/anime4k';
  static const String cacheSubdirectory = 'anime4k_shaders_v1';

  final AssetBundle _assetBundle;
  final Future<Directory> Function() _getTargetDirectory;
  final bool? _isWindows;

  static Future<Directory> _defaultTargetDirectory() async {
    final appSupportDir = await getApplicationSupportDirectory();
    return Directory(p.join(appSupportDir.path, cacheSubdirectory));
  }

  /// Ordered shader file chains per [Anime4kPreset].
  static List<String> shaderFileNamesFor(Anime4kPreset preset) {
    return switch (preset) {
      Anime4kPreset.off => const <String>[],
      Anime4kPreset.lite => const <String>[
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_S.glsl',
        'Anime4K_Upscale_CNN_x2_S.glsl',
      ],
      Anime4kPreset.balanced => const <String>[
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_M.glsl',
        'Anime4K_Upscale_CNN_x2_M.glsl',
      ],
      Anime4kPreset.hq => const <String>[
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_VL.glsl',
        'Anime4K_Upscale_CNN_x2_VL.glsl',
        'Anime4K_AutoDownscalePre_x2.glsl',
        'Anime4K_AutoDownscalePre_x4.glsl',
        'Anime4K_Upscale_CNN_x2_M.glsl',
      ],
    };
  }

  /// mpv `glsl-shaders` list separator (`;` on Windows, `:` on POSIX).
  static String get pathListSeparator => resolvePathListSeparator();

  /// Resolves mpv `glsl-shaders` list separator with optional [isWindows]
  /// override for deterministic cross-platform unit tests.
  static String resolvePathListSeparator({bool? isWindows}) {
    return (isWindows ?? Platform.isWindows) ? ';' : ':';
  }

  /// Extracts required `.glsl` files for [preset] into target directory if
  /// missing or empty, returning their absolute paths in pipeline order.
  Future<List<String>> ensureExtracted(Anime4kPreset preset) async {
    final fileNames = shaderFileNamesFor(preset);
    if (fileNames.isEmpty) {
      return const <String>[];
    }

    final targetDir = await _getTargetDirectory();
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final extractedPaths = <String>[];
    for (final fileName in fileNames) {
      final outFile = File(p.join(targetDir.path, fileName));
      if (!await outFile.exists() || await outFile.length() == 0) {
        final byteData = await _assetBundle.load('$assetPrefix/$fileName');
        final bytes = byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        );
        await outFile.writeAsBytes(bytes, flush: true);
      }
      extractedPaths.add(outFile.absolute.path);
    }
    return extractedPaths;
  }

  /// Applies [preset] to mpv `glsl-shaders` via [setProperty].
  Future<void> applyToMpvPropertySetter(
    Anime4kPreset preset,
    Future<void> Function(String key, String value) setProperty, {
    bool? isWindows,
  }) async {
    if (preset == Anime4kPreset.off) {
      await setProperty('glsl-shaders', '');
      return;
    }
    final paths = await ensureExtracted(preset);
    final separator = resolvePathListSeparator(
      isWindows: isWindows ?? _isWindows,
    );
    await setProperty('glsl-shaders', paths.join(separator));
  }

  /// Applies every mpv property from [style] sequentially via [setProperty].
  static Future<void> applySubtitleStyle(
    SubtitleStylePreferences style,
    Future<void> Function(String key, String value) setProperty,
  ) async {
    for (final entry in style.toMpvProperties().entries) {
      await setProperty(entry.key, entry.value);
    }
  }
}
