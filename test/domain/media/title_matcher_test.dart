// test/domain/media/title_matcher_test.dart
import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/domain/media/title_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('matchBest', () {
    test('returns null for an empty candidate list', () {
      expect(matchBest(<Anime1Category>[], '葬送的芙莉蓮'), isNull);
    });

    test('returns the exact title match', () {
      const target = Anime1Category(id: 1, title: '葬送的芙莉蓮');
      const other = Anime1Category(id: 2, title: '無關的番劇');
      final result = matchBest([other, target], '葬送的芙莉蓮');
      expect(result, target);
    });

    test('matches case-insensitively and ignores whitespace', () {
      const target = Anime1Category(id: 1, title: 'Attack On Titan');
      final result = matchBest([target], 'attack  on titan');
      expect(result, target);
    });

    test('normalizes full-width Latin characters to half-width', () {
      const target = Anime1Category(id: 1, title: 'ＦＲＩＥＲＥＮ');
      final result = matchBest([target], 'FRIEREN');
      expect(result, target);
    });

    test('rejects a different season even though one title contains the '
        'other', () {
      // "葬送的芙莉蓮" is season 1; "葬送的芙莉蓮 第二季" is season 2. Plain
      // containment scores these highly (0.67), which is exactly how a
      // wrong season used to get played -- see the AGE动漫 Re:Zero case
      // below.
      const target = Anime1Category(id: 1, title: '葬送的芙莉蓮 第二季');
      expect(matchBest([target], '葬送的芙莉蓮'), isNull);
    });

    test('matches the same season written with a different marker style', () {
      const target = Anime1Category(id: 1, title: '葬送的芙莉蓮 第二季');
      expect(matchBest([target], '葬送的芙莉蓮 第2期'), target);
    });

    test('returns null when no candidate is similar enough', () {
      const unrelated = Anime1Category(id: 1, title: '完全無關的標題');
      final result = matchBest([unrelated], '葬送的芙莉蓮');
      expect(result, isNull);
    });

    test('picks the highest-scoring candidate among several', () {
      const exact = Anime1Category(id: 1, title: '葬送的芙莉蓮');
      const partial = Anime1Category(id: 2, title: '葬送的芙莉蓮 特別篇');
      final result = matchBest([partial, exact], '葬送的芙莉蓮');
      expect(result, exact);
    });

    test('matches a Simplified-Chinese subject name against anime1.me\'s '
        'Traditional-Chinese title even when word order differs and the '
        'subject name carries extra subtitle text', () {
      const target = Anime1Category(id: 1948, title: '我是不才惡女');
      final result = matchBest([target], '恶女不才，请多关照 〇雏宫蝶鼠换身传〇');
      expect(result, target);
    });

    test('matches a reordered core title separated from an unrelated, '
        'much longer subtitle by a delimiter', () {
      const target = Anime1Category(id: 1, title: '太喜泼');
      final result = matchBest([target], '泼喜太，某个不相关的很长副标题内容');
      expect(result, target);
    });

    // The AGE动漫 wrong-cour bug: the site carries every Re:Zero season
    // except the one being watched, and used to serve 第四季 丧失篇's
    // episode 1 as if it were 第四季 夺还篇's.
    const reZeroSubjectName = 'Re：从零开始的异世界生活 第四季 夺还篇';
    const reZeroAgedmTitles = <String>[
      'Re：从零开始的异世界生活 第四季 丧失篇',
      'Re：从零开始的异世界生活 第三季 反击篇',
      'Re：从零开始的异世界生活 第三季',
      'Re：从零开始的异世界生活',
      'Re：从零开始的异世界生活 第二季',
      'Re：从零开始的异世界生活 新编集版',
      'Re：从零开始的异世界生活 冰结之绘',
      'Re：从零开始的异世界生活 Memory Snow',
    ];

    test('returns null when the site carries every season/cour except the '
        'one being watched', () {
      final candidates = [
        for (var i = 0; i < reZeroAgedmTitles.length; i++)
          Anime1Category(id: i, title: reZeroAgedmTitles[i]),
      ];
      expect(matchBest(candidates, reZeroSubjectName), isNull);
    });

    test('still finds the right cour when the site does carry it', () {
      const wanted = Anime1Category(id: 99, title: 'Re：从零开始的异世界生活 第四季 夺还篇');
      final candidates = [
        for (var i = 0; i < reZeroAgedmTitles.length; i++)
          Anime1Category(id: i, title: reZeroAgedmTitles[i]),
        wanted,
      ];
      expect(matchBest(candidates, reZeroSubjectName), wanted);
    });

    test('rejects a conflicting cour within the same season', () {
      const other = Anime1Category(id: 1, title: '鬼灭之刃 游郭篇');
      expect(matchBest([other], '鬼灭之刃 锻刀村篇'), isNull);
    });

    test('allows a candidate whose cour marker has no counterpart in the '
        'subject name', () {
      const target = Anime1Category(id: 1, title: '葬送的芙莉蓮 特別篇');
      expect(matchBest([target], '葬送的芙莉蓮'), target);
    });

    test('rejects a different season written in the Latin style', () {
      const target = Anime1Category(id: 1, title: 'Overlord Season 2');
      expect(matchBest([target], 'Overlord'), isNull);
      const ordinal = Anime1Category(id: 2, title: 'Overlord 2nd Season');
      expect(matchBest([ordinal], 'Overlord'), isNull);
    });

    test('does not match on a short shared prefix segment alone', () {
      // Both titles start with "Re：", which used to be split off as its
      // own segment and score a perfect 1.0 against itself.
      const unrelated = Anime1Category(id: 1, title: 'Re：CREATORS');
      expect(matchBest([unrelated], 'Re：从零开始的异世界生活'), isNull);
    });

    test('matches Simplified, Traditional, and Japanese kanji variants across '
        'common anime titles', () {
      final cases = <(String, String)>[
        ('葬送的芙莉莲', '葬送的芙莉蓮'),
        ('咒术回战', '咒術迴戰'),
        ('咒术回战', '呪術廻戦'),
        ('迷宫饭', '迷宮飯'),
        ('孤独摇滚', '孤獨搖滾'),
        ('胆大党', '膽大黨'),
        ('链锯人', '鏈鋸人'),
        ('青春猪头少年不会梦到兔女郎', '青春豬頭少年不會夢到兎女郎'),
        ('药师少女的独语', '藥師少女的獨語'),
        ('蔷薇少女', '薔薇少女'),
        ('樱花庄的宠物女孩', '櫻花莊的寵物女孩'),
        ('刀剑神域 圣剑篇', '刀劍神域 聖劍篇'),
        ('无职转生 异世界行进曲', '無職轉生 異世界行進曲'),
        ('苍蓝钢铁的琶音', '蒼藍鋼鐵的琶音'),
        ('辉夜大小姐想让我告白', '輝夜大小姐想讓我告白'),
        ('双星之阴阳师', '雙星之陰陽師'),
      ];
      for (final (simplified, variant) in cases) {
        final candidate = Anime1Category(id: 1, title: variant);
        expect(
          matchBest([candidate], simplified),
          candidate,
          reason: 'Expected "$simplified" to match "$variant"',
        );
      }
    });

    test('normalizes equivalent season markers (第二季, 第2季, 第贰季, Season 2, '
        '2nd Season, S2)', () {
      const markers = <String>[
        '葬送的芙莉莲 第二季',
        '葬送的芙莉蓮 第2季',
        '葬送的芙莉莲 第贰季',
        '葬送的芙莉蓮 Season 2',
        '葬送的芙莉蓮 2nd Season',
        '葬送的芙莉蓮 S2',
      ];
      for (final query in markers) {
        for (final candTitle in markers) {
          final candidate = Anime1Category(id: 1, title: candTitle);
          expect(
            matchBest([candidate], query),
            candidate,
            reason: 'Expected "$query" to match "$candTitle"',
          );
        }
      }
    });

    test('rejects S2 when searching season 1 and vice versa', () {
      const s2 = Anime1Category(id: 1, title: '葬送的芙莉蓮 S2');
      expect(matchBest([s2], '葬送的芙莉莲'), isNull);

      const s1 = Anime1Category(id: 2, title: '葬送的芙莉蓮');
      expect(matchBest([s1], '葬送的芙莉莲 Season 2'), isNull);
    });

    test('does not false-match unrelated series sharing a delimited season or '
        'part segment', () {
      const unrelatedSeason = Anime1Category(id: 1, title: '进击的巨人：第二季');
      expect(matchBest([unrelatedSeason], '葬送的芙莉莲：第二季'), isNull);

      const unrelatedPart = Anime1Category(id: 2, title: '进击的巨人：Part 2');
      expect(matchBest([unrelatedPart], '间谍过家家：Part 2'), isNull);
    });

    test('normalizes split-cour expressions (Part 2, 后半, 第2クール) and avoids '
        'matching Part 2 against bare Part 1', () {
      const part2Variants = <String>[
        '间谍过家家 Part 2',
        '間諜過家家 後半',
        '间谍过家家 后半',
        '間諜過家家 第2クール',
      ];
      for (final query in part2Variants) {
        for (final candTitle in part2Variants) {
          final candidate = Anime1Category(id: 1, title: candTitle);
          expect(
            matchBest([candidate], query),
            candidate,
            reason: 'Expected "$query" to match "$candTitle"',
          );
        }
      }

      // Bare title (Part 1) must not pick Part 2.
      const part2Only = Anime1Category(
        id: 10,
        title: '无职转生 ～到了异世界就拿出真本事～ Part 2',
      );
      expect(matchBest([part2Only], '无职转生 ～到了异世界就拿出真本事～'), isNull);

      // When both bare and Part 2 exist, Part 2 query prefers Part 2.
      const bare = Anime1Category(id: 11, title: '间谍过家家');
      const cour2 = Anime1Category(id: 12, title: '間諜過家家 後半');
      expect(matchBest([bare, cour2], '间谍过家家 Part 2'), cour2);
    });
  });

  group('matchBestAcrossQueries', () {
    test('returns best candidate across primary title and aliases', () {
      const jpCandidate = Anime1Category(id: 1, title: 'ダンジョン飯');
      const other = Anime1Category(id: 2, title: '無關動畫');
      final result = matchBestAcrossQueries(
        [other, jpCandidate],
        ['迷宫饭', '九井谅子迷宫饭', 'ダンジョン飯'],
      );
      expect(result, jpCandidate);
    });

    test('picks candidate with highest score across all query titles', () {
      const loose = Anime1Category(id: 1, title: '間諜過家家 特別篇');
      const exactAlias = Anime1Category(id: 2, title: '間諜家家酒');
      final result = matchBestAcrossQueries(
        [loose, exactAlias],
        ['间谍过家家', '间谍家家酒'],
      );
      expect(result, exactAlias);
    });

    test('returns null when targetTitles is empty or all below threshold', () {
      const candidate = Anime1Category(id: 1, title: '葬送的芙莉蓮');
      expect(matchBestAcrossQueries([candidate], const []), isNull);
      expect(matchBestAcrossQueries([candidate], ['完全不同的番剧']), isNull);
    });
  });

  group('titleSimilarity', () {
    test('identical strings score 1.0', () {
      expect(titleSimilarity('恶女不才，请多关照', '恶女不才，请多关照'), 1.0);
    });

    test('empty input scores 0', () {
      expect(titleSimilarity('', '恶女不才'), 0);
      expect(titleSimilarity('恶女不才', ''), 0);
      expect(titleSimilarity('', ''), 0);
    });

    test('containment scores by length ratio', () {
      expect(titleSimilarity('abcd', 'ab'), 0.5);
      expect(titleSimilarity('ab', 'abcd'), 0.5);
    });

    test('disjoint character sets score 0', () {
      expect(titleSimilarity('abc', 'xyz'), 0);
    });

    test('partial overlap scores by character-set ratio', () {
      // {a,b,c} vs {a,b,d}: intersection 2, union 4.
      expect(titleSimilarity('abc', 'abd'), 0.5);
    });

    test('a matching Mikan card title outranks an unrelated one', () {
      const subjectName = '恶女不才，请多关照 ～雏宫蝶鼠换身传～';
      const match = '恶女不才，请多关照'; // plausible Mikan 条目 card title
      const decoy = '不完美恶女 剧场版';
      expect(
        titleSimilarity(match, subjectName),
        greaterThan(titleSimilarity(decoy, subjectName)),
      );
    });

    test('penalizes season mismatch so season 1 does not score high against '
        'season 2', () {
      expect(titleSimilarity('葬送的芙莉莲', '葬送的芙莉蓮 第二季'), lessThan(matchThreshold));
      expect(
        titleSimilarity('葬送的芙莉莲 Season 2', '葬送的芙莉蓮'),
        lessThan(matchThreshold),
      );
    });
  });
}
