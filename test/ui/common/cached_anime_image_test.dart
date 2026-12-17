import 'dart:convert';
import 'dart:typed_data';

import 'package:animeko_flutter/data/cache/image_disk_cache.dart';
import 'package:animeko_flutter/ui/common/anime_cover_card.dart';
import 'package:animeko_flutter/ui/common/anime_list_item.dart';
import 'package:animeko_flutter/ui/common/cached_anime_image.dart';
import 'package:animeko_flutter/ui/home/trending_carousel.dart';
import 'package:animeko_flutter/domain/subject_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockImageDiskCache extends Mock implements ImageDiskCache {}

// Minimal valid 1x1 transparent PNG.
final Uint8List _valid1x1Png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  group('CachedAnimeImage.resolveCacheWidth', () {
    test(
      'scales logical width by devicePixelRatio and caps at maxCacheWidth',
      () {
        expect(
          CachedAnimeImage.resolveCacheWidth(
            devicePixelRatio: 2.0,
            width: 120,
            maxCacheWidth: 480,
          ),
          240,
        );
        expect(
          CachedAnimeImage.resolveCacheWidth(
            devicePixelRatio: 3.0,
            width: 300,
            maxCacheWidth: 480,
          ),
          480,
        );
      },
    );

    test('falls back to maxCacheWidth when width is null or non-finite', () {
      expect(
        CachedAnimeImage.resolveCacheWidth(
          devicePixelRatio: 2.0,
          width: null,
          maxCacheWidth: 480,
        ),
        480,
      );
      expect(
        CachedAnimeImage.resolveCacheWidth(
          devicePixelRatio: 2.0,
          width: double.infinity,
          maxCacheWidth: 480,
        ),
        480,
      );
    });
  });

  group('CachedAnimeImage widget', () {
    testWidgets(
      'falls back cleanly to Image.network with ResizeImage in widget tests without ProviderScope',
      (tester) async {
        await tester.pumpWidget(
          const MediaQuery(
            data: MediaQueryData(devicePixelRatio: 2.0),
            child: MaterialApp(
              home: Scaffold(
                body: CachedAnimeImage(
                  imageUrl: 'https://example.com/cover.jpg',
                  width: 100,
                ),
              ),
            ),
          ),
        );

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<ResizeImage>());
        final resize = image.image as ResizeImage;
        expect(resize.width, 200);
        expect(resize.imageProvider, isA<NetworkImage>());
      },
    );

    testWidgets(
      'uses injected ImageDiskCache and decodes MemoryImage via ResizeImage',
      (tester) async {
        final mockCache = MockImageDiskCache();
        when(
          () => mockCache.getOrFetch('https://example.com/cached.png'),
        ).thenAnswer((_) async => _valid1x1Png);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 2.0),
            child: MaterialApp(
              home: Scaffold(
                body: CachedAnimeImage(
                  imageUrl: 'https://example.com/cached.png',
                  width: 150,
                  cache: mockCache,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        verify(
          () => mockCache.getOrFetch('https://example.com/cached.png'),
        ).called(1);
        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<ResizeImage>());
        final resize = image.image as ResizeImage;
        expect(resize.width, 300);
        expect(resize.imageProvider, isA<MemoryImage>());
      },
    );

    testWidgets(
      'falls back to Image.network when injected cache returns null',
      (tester) async {
        final mockCache = MockImageDiskCache();
        when(
          () => mockCache.getOrFetch('https://example.com/miss.png'),
        ).thenAnswer((_) async => null);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CachedAnimeImage(
                imageUrl: 'https://example.com/miss.png',
                cache: mockCache,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<ResizeImage>());
        final resize = image.image as ResizeImage;
        expect(resize.imageProvider, isA<NetworkImage>());
      },
    );

    testWidgets(
      'renders placeholder icon when URL is empty with injected cache',
      (tester) async {
        final mockCache = MockImageDiskCache();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CachedAnimeImage(imageUrl: '   ', cache: mockCache),
            ),
          ),
        );
        await tester.pump();

        expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
        verifyNever(() => mockCache.getOrFetch(any()));
      },
    );

    testWidgets(
      'AnimeCoverCard, AnimeListItem, and TrendingCarousel wire CachedAnimeImage',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    const SizedBox(
                      width: 120,
                      child: AnimeCoverCard(
                        imageUrl: 'https://example.com/1.jpg',
                        title: 'Card',
                      ),
                    ),
                    const AnimeListItem(
                      imageUrl: 'https://example.com/2.jpg',
                      title: 'Item',
                      subtitle: 'Sub',
                    ),
                    SizedBox(
                      height: 180,
                      child: TrendingCarousel(
                        cards: const [
                          SubjectCard(
                            id: 1,
                            name: 'Hero',
                            imageUrl: 'https://example.com/3.jpg',
                          ),
                        ],
                        onTap: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(CachedAnimeImage), findsNWidgets(3));
      },
    );
  });
}
