import 'dart:async';
import 'dart:io';

import 'package:animeko_flutter/data/cache/image_disk_cache.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio dio;
  late Directory tempRoot;
  late ImageDiskCache cache;

  final sampleBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);

  Response<List<int>> bytesResponse(String url, List<int> data) {
    return Response<List<int>>(
      data: data,
      requestOptions: RequestOptions(path: url),
      statusCode: 200,
    );
  }

  setUp(() async {
    dio = MockDio();
    tempRoot = await Directory.systemTemp.createTemp('animeko_img_cache_test_');
    cache = ImageDiskCache(dio: dio, tempDirProvider: () async => tempRoot);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('cacheFileNameForUrl is deterministic and distinct across URLs', () {
    final a1 = ImageDiskCache.cacheFileNameForUrl(
      'https://lain.bgm.tv/pic/a.jpg',
    );
    final a2 = ImageDiskCache.cacheFileNameForUrl(
      'https://lain.bgm.tv/pic/a.jpg',
    );
    final b = ImageDiskCache.cacheFileNameForUrl(
      'https://lain.bgm.tv/pic/b.jpg',
    );

    expect(a1, equals(a2));
    expect(a1, isNot(equals(b)));
    expect(a1, matches(RegExp(r'^[0-9a-f]{16}\.img$')));
  });

  test(
    'getOrFetch returns null for empty or non-http URLs without network call',
    () async {
      expect(await cache.getOrFetch(''), isNull);
      expect(await cache.getOrFetch('   '), isNull);
      expect(await cache.getOrFetch('file:///tmp/a.png'), isNull);

      verifyNever(
        () => dio.get<List<int>>(any(), options: any(named: 'options')),
      );
    },
  );

  test(
    'getOrFetch fetches on miss, writes to animeko_image_cache, and hits disk on second call',
    () async {
      const url = 'https://lain.bgm.tv/pic/cover/l/01.jpg';
      when(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).thenAnswer((_) async => bytesResponse(url, sampleBytes));

      final first = await cache.getOrFetch(url);
      expect(first, equals(sampleBytes));

      final cacheDir = Directory(p.join(tempRoot.path, 'animeko_image_cache'));
      expect(await cacheDir.exists(), isTrue);

      final second = await cache.getOrFetch(url);
      expect(second, equals(sampleBytes));
      verify(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).called(1);
    },
  );

  test(
    'concurrent getOrFetch calls for the same URL deduplicate network requests',
    () async {
      const url = 'https://lain.bgm.tv/pic/cover/l/concurrent.jpg';
      final completer = Completer<Response<List<int>>>();
      when(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).thenAnswer((_) => completer.future);

      final f1 = cache.getOrFetch(url);
      final f2 = cache.getOrFetch(url);

      completer.complete(bytesResponse(url, sampleBytes));
      final results = await Future.wait([f1, f2]);

      expect(results[0], equals(sampleBytes));
      expect(results[1], equals(sampleBytes));
      verify(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).called(1);
    },
  );

  test(
    'getOrFetch returns null when network fails and does not persist corrupt file',
    () async {
      const url = 'https://lain.bgm.tv/pic/cover/l/fail.jpg';
      when(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).thenThrow(DioException(requestOptions: RequestOptions(path: url)));

      expect(await cache.getOrFetch(url), isNull);
      expect(await cache.getCacheSizeBytes(), 0);
    },
  );

  test(
    'getOrFetch still returns downloaded bytes if tempDirProvider throws MissingPluginException',
    () async {
      const url = 'https://lain.bgm.tv/pic/cover/l/no_plugin.jpg';
      when(
        () => dio.get<List<int>>(url, options: any(named: 'options')),
      ).thenAnswer((_) async => bytesResponse(url, sampleBytes));

      final noDiskCache = ImageDiskCache(
        dio: dio,
        tempDirProvider: () => Future.error(
          MissingPluginException(
            'No implementation found for getTemporaryDirectory',
          ),
        ),
      );

      final bytes = await noDiskCache.getOrFetch(url);
      expect(bytes, equals(sampleBytes));
      expect(await noDiskCache.getCacheSizeBytes(), 0);
    },
  );

  test('getCacheSizeBytes and clear manage cached files accurately', () async {
    const url1 = 'https://lain.bgm.tv/pic/1.jpg';
    const url2 = 'https://lain.bgm.tv/pic/2.jpg';
    when(
      () => dio.get<List<int>>(url1, options: any(named: 'options')),
    ).thenAnswer((_) async => bytesResponse(url1, [1, 2, 3]));
    when(
      () => dio.get<List<int>>(url2, options: any(named: 'options')),
    ).thenAnswer((_) async => bytesResponse(url2, [4, 5, 6, 7, 8]));

    expect(await cache.getCacheSizeBytes(), 0);

    await cache.getOrFetch(url1);
    await cache.getOrFetch(url2);
    expect(await cache.getCacheSizeBytes(), 8);

    await cache.clear();
    expect(await cache.getCacheSizeBytes(), 0);
  });

  test('imageDiskCacheProvider retains the same ImageDiskCache instance', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final first = container.read(imageDiskCacheProvider);
    final second = container.read(imageDiskCacheProvider);
    expect(identical(first, second), isTrue);
  });
}
