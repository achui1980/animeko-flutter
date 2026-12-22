import 'dart:io';

import 'package:animeko_flutter/data/play/anime4k_shader_manager.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountingAssetBundle extends CachingAssetBundle {
  int loadCount = 0;

  @override
  Future<ByteData> load(String key) async {
    loadCount++;
    return rootBundle.load(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anime4k_shader_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Anime4kShaderManager', () {
    test('shaderFileNamesFor returns expected chains per preset', () {
      expect(
        Anime4kShaderManager.shaderFileNamesFor(Anime4kPreset.off),
        isEmpty,
      );
      expect(Anime4kShaderManager.shaderFileNamesFor(Anime4kPreset.lite), [
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_S.glsl',
        'Anime4K_Upscale_CNN_x2_S.glsl',
      ]);
      expect(Anime4kShaderManager.shaderFileNamesFor(Anime4kPreset.balanced), [
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_M.glsl',
        'Anime4K_Upscale_CNN_x2_M.glsl',
      ]);
      expect(Anime4kShaderManager.shaderFileNamesFor(Anime4kPreset.hq), [
        'Anime4K_Clamp_Highlights.glsl',
        'Anime4K_Restore_CNN_VL.glsl',
        'Anime4K_Upscale_CNN_x2_VL.glsl',
        'Anime4K_AutoDownscalePre_x2.glsl',
        'Anime4K_AutoDownscalePre_x4.glsl',
        'Anime4K_Upscale_CNN_x2_M.glsl',
      ]);
    });

    test('pathListSeparator uses : on POSIX and ; on Windows', () {
      expect(
        Anime4kShaderManager.resolvePathListSeparator(isWindows: false),
        ':',
      );
      expect(
        Anime4kShaderManager.resolvePathListSeparator(isWindows: true),
        ';',
      );
      expect(
        Anime4kShaderManager.pathListSeparator,
        Platform.isWindows ? ';' : ':',
      );
    });

    test(
      'ensureExtracted extracts real bundled GLSL shaders from rootBundle',
      () async {
        final targetDir = Directory('${tempDir.path}/anime4k_shaders_v1');
        final manager = Anime4kShaderManager(
          getTargetDirectory: () async => targetDir,
        );

        expect(await manager.ensureExtracted(Anime4kPreset.off), isEmpty);

        for (final preset in [
          Anime4kPreset.lite,
          Anime4kPreset.balanced,
          Anime4kPreset.hq,
        ]) {
          final paths = await manager.ensureExtracted(preset);
          final expectedNames = Anime4kShaderManager.shaderFileNamesFor(preset);
          expect(paths, hasLength(expectedNames.length));
          for (var i = 0; i < paths.length; i++) {
            final file = File(paths[i]);
            expect(file.isAbsolute, isTrue);
            expect(paths[i], endsWith(expectedNames[i]));
            expect(await file.exists(), isTrue);
            final content = await file.readAsString();
            expect(content, contains('//!HOOK'));
          }
        }
      },
    );

    test(
      'ensureExtracted skips existing non-empty files and overwrites empty ones',
      () async {
        final countingBundle = _CountingAssetBundle();
        final manager = Anime4kShaderManager(
          assetBundle: countingBundle,
          getTargetDirectory: () async => tempDir,
        );

        final firstPaths = await manager.ensureExtracted(Anime4kPreset.lite);
        expect(countingBundle.loadCount, 3);

        // Second run should reuse all 3 extracted files without reloading.
        await manager.ensureExtracted(Anime4kPreset.lite);
        expect(countingBundle.loadCount, 3);

        // Truncate one file to 0 bytes; only that file should be re-extracted.
        await File(firstPaths[1]).writeAsBytes(const <int>[]);
        await manager.ensureExtracted(Anime4kPreset.lite);
        expect(countingBundle.loadCount, 4);
        expect(await File(firstPaths[1]).length(), greaterThan(0));
      },
    );

    test(
      'applyToMpvPropertySetter clears shaders on off and joins paths with platform separator',
      () async {
        final calls = <MapEntry<String, String>>[];
        Future<void> recordProp(String key, String value) async {
          calls.add(MapEntry(key, value));
        }

        final posixManager = Anime4kShaderManager(
          getTargetDirectory: () async => tempDir,
          isWindows: false,
        );
        await posixManager.applyToMpvPropertySetter(
          Anime4kPreset.off,
          recordProp,
        );
        expect(calls.single.key, 'glsl-shaders');
        expect(calls.single.value, '');

        calls.clear();
        await posixManager.applyToMpvPropertySetter(
          Anime4kPreset.balanced,
          recordProp,
        );
        expect(calls.single.key, 'glsl-shaders');
        expect(calls.single.value.split(':'), hasLength(3));

        calls.clear();
        await posixManager.applyToMpvPropertySetter(
          Anime4kPreset.balanced,
          recordProp,
          isWindows: true,
        );
        expect(calls.single.key, 'glsl-shaders');
        expect(calls.single.value.split(';'), hasLength(3));
      },
    );

    test(
      'applySubtitleStyle applies all mpv subtitle properties sequentially',
      () async {
        final applied = <MapEntry<String, String>>[];
        const style = SubtitleStylePreferences(
          fontSize: 56,
          borderSize: 3.0,
          verticalPosition: 92,
          colorArgb: SubtitleStylePreferences.warmYellowArgb,
          backgroundOpacity: 0.5,
          overrideAss: true,
        );

        await Anime4kShaderManager.applySubtitleStyle(style, (
          key,
          value,
        ) async {
          applied.add(MapEntry(key, value));
        });

        expect(Map.fromEntries(applied), style.toMpvProperties());
        expect(applied, hasLength(style.toMpvProperties().length));
      },
    );

    test('anime4kShaderManagerProvider provides keepAlive instance', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(anime4kShaderManagerProvider);
      final second = container.read(anime4kShaderManagerProvider);
      expect(identical(first, second), isTrue);
    });
  });
}
