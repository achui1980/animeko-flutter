import 'package:animeko_flutter/data/rss/rss_media_source.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/episode_source_matcher.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEpisode implements MediaEpisode {
  const _FakeEpisode(this.sourceId, this.title);
  @override
  final String sourceId;
  @override
  final String title;
}

void main() {
  group('matchEpisodeSources', () {
    test('returns one match per source at the same ordinal position', () {
      final merged = [
        const MergedEpisode(episode: _FakeEpisode('a', 'A第1集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('a', 'A第2集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('b', 'B第1集'), sourceId: 'b'),
        const MergedEpisode(episode: _FakeEpisode('b', 'B第2集'), sourceId: 'b'),
      ];

      final result = matchEpisodeSources(ordinalIndex: 1, allMerged: merged);

      expect(result.map((e) => e.episode.title), ['A第2集', 'B第2集']);
    });

    test('skips a source that has fewer episodes than ordinalIndex', () {
      final merged = [
        const MergedEpisode(episode: _FakeEpisode('a', 'A第1集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('b', 'B第1集'), sourceId: 'b'),
        const MergedEpisode(episode: _FakeEpisode('b', 'B第2集'), sourceId: 'b'),
      ];

      final result = matchEpisodeSources(ordinalIndex: 1, allMerged: merged);

      expect(result.map((e) => e.episode.title), ['B第2集']);
    });

    test(
      'returns an empty list when no source has an episode at that position',
      () {
        final merged = [
          const MergedEpisode(
            episode: _FakeEpisode('a', 'A第1集'),
            sourceId: 'a',
          ),
        ];

        final result = matchEpisodeSources(ordinalIndex: 5, allMerged: merged);

        expect(result, isEmpty);
      },
    );

    test('returns an empty list for an empty input list', () {
      final result = matchEpisodeSources(ordinalIndex: 0, allMerged: const []);

      expect(result, isEmpty);
    });

    test('matches an RssEpisode by episodeNumber rather than by position', () {
      final rssEpisode10 = RssEpisode(
        sourceId: 'mikan',
        title: '第 10 集',
        episodeNumber: 10,
        releases: const [],
      );
      final rssEpisode11 = RssEpisode(
        sourceId: 'mikan',
        title: '第 11 集',
        episodeNumber: 11,
        releases: const [],
      );
      // Deliberately out of position order: index 0 is episode 11, index 1 is
      // episode 10, to prove matching is by episodeNumber, not list position.
      final merged = [
        MergedEpisode(episode: rssEpisode11, sourceId: 'mikan'),
        MergedEpisode(episode: rssEpisode10, sourceId: 'mikan'),
      ];

      // Bangumi grid ordinalIndex 9 (0-based) == episode number 10 (1-based).
      final matches = matchEpisodeSources(ordinalIndex: 9, allMerged: merged);

      expect(matches, hasLength(1));
      expect((matches.single.episode as RssEpisode).episodeNumber, 10);
    });

    test('returns no match for an RssEpisode source when the requested episode '
        'number was never published', () {
      final rssEpisode5 = RssEpisode(
        sourceId: 'mikan',
        title: '第 5 集',
        episodeNumber: 5,
        releases: const [],
      );
      final merged = [MergedEpisode(episode: rssEpisode5, sourceId: 'mikan')];

      // ordinalIndex 6 -> wanted episode number 7, which does not exist.
      final matches = matchEpisodeSources(ordinalIndex: 6, allMerged: merged);

      expect(matches, isEmpty);
    });

    test('non-RssEpisode sources continue to match purely by position', () {
      const episodeA = _FakeEpisode('anime1', 'Episode A');
      const episodeB = _FakeEpisode('anime1', 'Episode B');
      final merged = [
        MergedEpisode(episode: episodeA, sourceId: 'anime1'),
        MergedEpisode(episode: episodeB, sourceId: 'anime1'),
      ];

      final matches = matchEpisodeSources(ordinalIndex: 1, allMerged: merged);

      expect(matches, hasLength(1));
      expect(matches.single.episode.title, 'Episode B');
    });
  });

  group('EpisodeSourceIndex', () {
    test('matchesAt agrees with matchEpisodeSources for every ordinal', () {
      final merged = [
        const MergedEpisode(episode: _FakeEpisode('a', 'A第1集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('a', 'A第2集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('b', 'B第1集'), sourceId: 'b'),
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: '第 3 集',
            episodeNumber: 3,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
      ];
      final index = EpisodeSourceIndex.from(merged);

      for (var ordinalIndex = 0; ordinalIndex < 6; ordinalIndex++) {
        expect(
          index.matchesAt(ordinalIndex).map((e) => e.episode.title),
          matchEpisodeSources(
            ordinalIndex: ordinalIndex,
            allMerged: merged,
          ).map((e) => e.episode.title),
          reason: 'mismatch at ordinalIndex $ordinalIndex',
        );
      }
    });

    // The grid calls this once per rendered button, so the index must be
    // reusable rather than consumed by the first lookup.
    test('stays correct across repeated lookups of the same index', () {
      final index = EpisodeSourceIndex.from([
        const MergedEpisode(episode: _FakeEpisode('a', 'A第1集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('a', 'A第2集'), sourceId: 'a'),
      ]);

      expect(index.matchesAt(1).single.episode.title, 'A第2集');
      expect(index.matchesAt(1).single.episode.title, 'A第2集');
      expect(index.matchesAt(0).single.episode.title, 'A第1集');
      expect(index.matchesAt(1).single.episode.title, 'A第2集');
    });

    test('matches an RssEpisode by episodeNumber, not by position', () {
      final index = EpisodeSourceIndex.from([
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: '第 11 集',
            episodeNumber: 11,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: '第 10 集',
            episodeNumber: 10,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
      ]);

      expect(
        (index.matchesAt(9).single.episode as RssEpisode).episodeNumber,
        10,
      );
    });

    // Preserves the pre-index behaviour of a linear first-match scan: when a
    // feed publishes the same episode number twice, the earlier entry wins.
    test('keeps the first entry when a source repeats an episode number', () {
      final index = EpisodeSourceIndex.from([
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: 'first 第 1 集',
            episodeNumber: 1,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: 'duplicate 第 1 集',
            episodeNumber: 1,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
      ]);

      expect(index.matchesAt(0).single.episode.title, 'first 第 1 集');
    });

    test('an index over an empty list matches nothing', () {
      final index = EpisodeSourceIndex.from(const []);

      expect(index.matchesAt(0), isEmpty);
      expect(index.matchesAt(99), isEmpty);
    });
  });

  group('parseMainEpisodeNumber', () {
    test('extracts integer episode numbers across scraper formats', () {
      expect(parseMainEpisodeNumber('第05集'), 5);
      expect(parseMainEpisodeNumber('05'), 5);
      expect(parseMainEpisodeNumber('第5话'), 5);
      expect(parseMainEpisodeNumber('第 12 話'), 12);
      expect(parseMainEpisodeNumber('EP05'), 5);
      expect(parseMainEpisodeNumber('ep.5'), 5);
      expect(parseMainEpisodeNumber('S01E08'), 8);
      expect(parseMainEpisodeNumber('葬送的芙莉蓮 [05]'), 5);
      expect(parseMainEpisodeNumber('05集'), 5);
      expect(parseMainEpisodeNumber('09v2'), 9);
      expect(parseMainEpisodeNumber('第0集'), 0);
    });

    test('ignores specials, OVAs, PVs, recaps, decimals, and pure text', () {
      expect(parseMainEpisodeNumber('SP'), isNull);
      expect(parseMainEpisodeNumber('SP01'), isNull);
      expect(parseMainEpisodeNumber('OVA'), isNull);
      expect(parseMainEpisodeNumber('OVA1'), isNull);
      expect(parseMainEpisodeNumber('OAD'), isNull);
      expect(parseMainEpisodeNumber('PV'), isNull);
      expect(parseMainEpisodeNumber('PV2'), isNull);
      expect(parseMainEpisodeNumber('总集篇'), isNull);
      expect(parseMainEpisodeNumber('第6集 总集篇'), isNull);
      expect(parseMainEpisodeNumber('第6.5集'), isNull);
      expect(parseMainEpisodeNumber('06.5'), isNull);
      expect(parseMainEpisodeNumber('特别篇'), isNull);
      expect(parseMainEpisodeNumber('剧场版 咒术回战 0'), isNull);
      expect(parseMainEpisodeNumber('Episode A'), isNull);
      expect(parseMainEpisodeNumber('旅途的开始'), isNull);
    });
  });

  group('smart episode alignment & sourceOffsets', () {
    SubjectEpisode mainEp(int n, {String? ep, num? sort}) => SubjectEpisode(
      episodeId: 100 + n,
      sort: sort ?? n,
      ep: ep ?? '$n',
      type: 'MAIN',
      name: 'EP $n',
      nameCn: '第$n集',
      airdate: '2026-01-01',
    );

    const specialEp = SubjectEpisode(
      episodeId: 99,
      sort: 0,
      ep: null,
      type: 'SPECIAL',
      name: 'SP',
      nameCn: '特别篇',
      airdate: '2026-01-01',
    );

    test(
      'ignores SP/PV/总集篇 on online scraper and matches MAIN episode by number',
      () {
        final merged = [
          const MergedEpisode(episode: _FakeEpisode('a', 'PV1'), sourceId: 'a'),
          const MergedEpisode(episode: _FakeEpisode('a', 'SP'), sourceId: 'a'),
          const MergedEpisode(
            episode: _FakeEpisode('a', '第01集'),
            sourceId: 'a',
          ),
          const MergedEpisode(episode: _FakeEpisode('a', '总集篇'), sourceId: 'a'),
          const MergedEpisode(
            episode: _FakeEpisode('a', '第02集'),
            sourceId: 'a',
          ),
        ];

        final index = EpisodeSourceIndex.from(merged);
        expect(index.matchesAt(0, episode: mainEp(1)).single.title, '第01集');
        expect(index.matchesAt(1, episode: mainEp(2)).single.title, '第02集');
        // Episode 3 not yet published on source 'a' -> no false positional hit.
        expect(index.matchesAt(2, episode: mainEp(3)), isEmpty);
      },
    );

    test(
      'aligns MAIN episode even when Bangumi grid has leading SPECIAL shifting ordinalIndex',
      () {
        final merged = [
          const MergedEpisode(episode: _FakeEpisode('a', '01'), sourceId: 'a'),
          const MergedEpisode(episode: _FakeEpisode('a', '02'), sourceId: 'a'),
        ];

        // ordinalIndex is 1 because index 0 in the Bangumi grid was a SPECIAL,
        // while mainEp(1) is still episode 1.
        final matches = matchEpisodeSources(
          ordinalIndex: 1,
          episode: mainEp(1),
          allMerged: merged,
        );
        expect(matches.single.title, '01');
      },
    );

    test('applies positive and negative sourceOffsets to numbered scrapers', () {
      // Source 'a' numbered SP as 第01集, shifting main episodes by +1.
      // Source 'b' restarted season 2 at EP01 while Bangumi uses ep=13 (-12).
      final merged = [
        const MergedEpisode(episode: _FakeEpisode('a', '第01集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('a', '第02集'), sourceId: 'a'),
        const MergedEpisode(episode: _FakeEpisode('b', 'EP01'), sourceId: 'b'),
        const MergedEpisode(episode: _FakeEpisode('b', 'EP02'), sourceId: 'b'),
      ];

      final index = EpisodeSourceIndex.from(
        merged,
        sourceOffsets: const {'a': 1, 'b': -12},
      );

      // For ep=1 on source 'a' (+1 -> 第02集); on source 'b' (1 - 12 = -11 -> none).
      expect(index.matchesAt(0, episode: mainEp(1)).map((m) => m.title), [
        '第02集',
      ]);

      // For ep=13 on source 'b' (13 - 12 = 1 -> EP01).
      expect(index.matchesAt(0, episode: mainEp(13)).map((m) => m.title), [
        'EP01',
      ]);
    });

    test(
      'falls back to ordinalIndex + offset for pure-text titles or SPECIAL episodes and skips out-of-bounds',
      () {
        final merged = [
          const MergedEpisode(
            episode: _FakeEpisode('a', '序章 旅途的起点'),
            sourceId: 'a',
          ),
          const MergedEpisode(
            episode: _FakeEpisode('a', '第一幕 邂逅'),
            sourceId: 'a',
          ),
        ];

        final plusOne = EpisodeSourceIndex.from(
          merged,
          sourceOffsets: const {'a': 1},
        );
        expect(plusOne.matchesAt(0, episode: mainEp(1)).single.title, '第一幕 邂逅');
        expect(plusOne.matchesAt(1, episode: mainEp(2)), isEmpty);

        final minusOne = EpisodeSourceIndex.from(
          merged,
          sourceOffsets: const {'a': -1},
        );
        // Negative index (0 + -1 = -1) is safely skipped without RangeError.
        expect(minusOne.matchesAt(0, episode: specialEp), isEmpty);
        expect(
          minusOne.matchesAt(1, episode: specialEp).single.title,
          '序章 旅途的起点',
        );
      },
    );

    test('applies sourceOffsets to RSS (Mikan) episodeNumber lookup', () {
      final merged = [
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: '第 1 集',
            episodeNumber: 1,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
        MergedEpisode(
          episode: RssEpisode(
            sourceId: 'mikan',
            title: '第 2 集',
            episodeNumber: 2,
            releases: const [],
          ),
          sourceId: 'mikan',
        ),
      ];

      final plusOne = EpisodeSourceIndex.from(
        merged,
        sourceOffsets: const {'mikan': 1},
      );
      expect(
        (plusOne.matchesAt(0, episode: mainEp(1)).single.episode as RssEpisode)
            .episodeNumber,
        2,
      );

      final minusTwelve = EpisodeSourceIndex.from(
        merged,
        sourceOffsets: const {'mikan': -12},
      );
      expect(
        (minusTwelve.matchesAt(0, episode: mainEp(13)).single.episode
                as RssEpisode)
            .episodeNumber,
        1,
      );
    });
  });
}
