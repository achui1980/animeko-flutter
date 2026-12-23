// test/domain/play/episode_skip_controller_test.dart
import 'dart:convert';

import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/play/episode_skip_controller.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/subject/subject_detail_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubSubjectDetailController extends SubjectDetailController {
  _StubSubjectDetailController(this._detail);

  final SubjectDetail _detail;

  @override
  Future<SubjectDetail> build({required int subjectId}) async => _detail;
}

class _ThrowingSubjectDetailController extends SubjectDetailController {
  @override
  Future<SubjectDetail> build({required int subjectId}) async {
    throw StateError('network offline');
  }
}

class _FakeMalMapper extends AniListMalMapper {
  _FakeMalMapper(this._malId, {this.shouldThrow = false});

  final int? _malId;
  final bool shouldThrow;
  int calls = 0;

  @override
  Future<int?> resolveMalId(SubjectDetail subject) async {
    calls++;
    if (shouldThrow) {
      throw StateError('AniList GraphQL returned errors');
    }
    return _malId;
  }
}

class _SaveThrowingSkipCacheRepository extends SkipCacheRepository {
  _SaveThrowingSkipCacheRepository(super.db);

  @override
  Future<void> saveSkipIntervals(
    int malId,
    String episodeNumber,
    List<CloudSkipInterval> intervals,
  ) async {
    throw StateError('sqlite disk full');
  }
}

class _ThrowingPrefsStorage extends PlaybackPreferencesStorage {
  _ThrowingPrefsStorage(super.prefs);

  @override
  Future<void> setSubjectOpSpanSec(int subjectId, int seconds) {
    return Future<void>.error(StateError('prefs write rejected'));
  }
}

class _FakeAniskipApi extends AniskipApi {
  _FakeAniskipApi(this._intervals, {this.shouldThrow = false});

  final List<CloudSkipInterval> _intervals;
  final bool shouldThrow;
  int calls = 0;

  @override
  Future<List<CloudSkipInterval>> fetchSkipIntervals({
    required int malId,
    required String episodeNumber,
  }) async {
    calls++;
    if (shouldThrow) {
      throw StateError('aniskip 503');
    }
    return _intervals;
  }
}

const _frierenDetail = SubjectDetail(
  id: 400602,
  name: '葬送のフリーレン',
  nameCn: '葬送的芙莉莲',
  summary: '',
  airDate: '2023-09-29',
  tags: [],
  selfRating: SelfRating(score: 0, tags: [], isPrivate: false),
  platform: 'TV',
);

void main() {
  group('with in-memory SkipCacheRepository', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'loads cloud intervals, caches MAL + skip times, and remembers subject OP span',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        final fakeMapper = _FakeMalMapper(52991);
        final fakeAniskip = _FakeAniskipApi(const [
          CloudSkipInterval(
            id: 'cloud-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 40),
            end: Duration(seconds: 132), // 92s span
            episodeLengthSec: 1420,
          ),
          CloudSkipInterval(
            id: 'cloud-ed',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1310),
            end: Duration(seconds: 1400),
            episodeLengthSec: 1420,
          ),
        ]);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(fakeMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
            subjectDetailControllerProvider(
              subjectId: 400602,
            ).overrideWith(() => _StubSubjectDetailController(_frierenDetail)),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '1',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);

        // Allow async _loadCloudAndPrefs() to settle.
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Provide actual duration from mpv so ±12s drift guard validates and OP span saves.
        container
            .read(provider.notifier)
            .updateDuration(const Duration(seconds: 1420));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final plan = container.read(provider);
        expect(plan.opening?.source, SkipSegmentSource.aniskip);
        expect(plan.opening?.canAutoSkip, isTrue);
        expect(plan.ending?.source, SkipSegmentSource.aniskip);
        expect(plan.fallbackOpSpanSec, 92);
        expect(prefsStorage.getSubjectOpSpanSec(400602), 92);
        expect(fakeMapper.calls, 1);
        expect(fakeAniskip.calls, 1);
        expect((await cacheRepo.readMalId(400602))?.malId, 52991);
        expect(await cacheRepo.readSkipIntervals(52991, '1'), hasLength(2));

        // Providing an L1 mpv OP chapter overrides L2 OP while keeping L2 ED.
        container
            .read(provider.notifier)
            .updateMpvChapters(
              jsonEncode([
                {'title': 'OP', 'time': 38.0},
                {'title': 'Main', 'time': 128.0},
              ]),
              duration: const Duration(seconds: 1420),
            );

        final merged = container.read(provider);
        expect(merged.opening?.source, SkipSegmentSource.mpvChapter);
        expect(merged.opening?.start, const Duration(seconds: 38));
        expect(merged.ending?.source, SkipSegmentSource.aniskip);
      },
    );

    test(
      'serves warm Drift cache without calling AniListMalMapper or AniskipApi',
      () async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_op_span_400602': 90,
        });
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        await cacheRepo.saveMalId(400602, 52991);
        await cacheRepo.saveSkipIntervals(52991, '2', const [
          CloudSkipInterval(
            id: 'cached-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 15),
            end: Duration(seconds: 105),
            episodeLengthSec: 1420,
          ),
        ]);

        final fakeMapper = _FakeMalMapper(52991);
        final fakeAniskip = _FakeAniskipApi(const []);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(fakeMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
            subjectDetailControllerProvider(
              subjectId: 400602,
            ).overrideWith(_ThrowingSubjectDetailController.new),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '2',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        container
            .read(provider.notifier)
            .updateDuration(const Duration(seconds: 1420));

        final plan = container.read(provider);
        expect(plan.opening?.id, 'aniskip-cached-op');
        expect(plan.opening?.canAutoSkip, isTrue);
        expect(fakeMapper.calls, 0);
        expect(fakeAniskip.calls, 0);
      },
    );

    test(
      'caches negative MAL lookup and skips AniskipApi when malId is null',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        final fakeMapper = _FakeMalMapper(null);
        final fakeAniskip = _FakeAniskipApi(const []);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(fakeMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
            subjectDetailControllerProvider(
              subjectId: 400602,
            ).overrideWith(() => _StubSubjectDetailController(_frierenDetail)),
          ],
        );
        addTearDown(container.dispose);

        final ep1Provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '1',
        );
        final sub1 = container.listen(ep1Provider, (_, _) {});
        addTearDown(sub1.close);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(fakeMapper.calls, 1);
        expect(fakeAniskip.calls, 0);
        final cachedNegative = await cacheRepo.readMalId(400602);
        expect(cachedNegative, isNotNull);
        expect(cachedNegative!.malId, isNull);

        // Subsequent episode reuses negative MAL cache without re-querying AniList.
        final ep2Provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '2',
        );
        final sub2 = container.listen(ep2Provider, (_, _) {});
        addTearDown(sub2.close);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(fakeMapper.calls, 1);
        expect(fakeAniskip.calls, 0);
      },
    );

    test(
      'does not overwrite remembered OP span when cloud interval fails ±12s drift guard',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        final fakeMapper = _FakeMalMapper(52991);
        final fakeAniskip = _FakeAniskipApi(const [
          CloudSkipInterval(
            id: 'drifted-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 40),
            end: Duration(seconds: 135), // 95s span
            episodeLengthSec: 1420,
          ),
        ]);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(fakeMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
            subjectDetailControllerProvider(
              subjectId: 400602,
            ).overrideWith(() => _StubSubjectDetailController(_frierenDetail)),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '1',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Actual stream is 1460s (+40s drift > 12s): manual segment kept, auto-skip off.
        container
            .read(provider.notifier)
            .updateDuration(const Duration(seconds: 1460));

        final plan = container.read(provider);
        expect(plan.opening?.source, SkipSegmentSource.aniskip);
        expect(plan.opening?.canAutoSkip, isFalse);
        expect(plan.fallbackOpSpanSec, 85);
        expect(prefsStorage.getSubjectOpSpanSec(400602), 85);
      },
    );

    test(
      'fails open when storage and cloud providers throw while keeping L1 chapters working',
      () async {
        final fakeAniskip = _FakeAniskipApi(const [], shouldThrow: true);
        final container = ProviderContainer(
          overrides: [
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => throw StateError('no prefs binding'),
            ),
            skipCacheRepositoryProvider.overrideWith(
              (ref) => throw StateError('no db in widget harness'),
            ),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 42,
          episodeNumber: '1',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(container.read(provider).segments, isEmpty);
        expect(container.read(provider).fallbackOpSpanSec, 85);

        // L1 chapters arriving before duration and then receiving updateDuration still resolve.
        container
            .read(provider.notifier)
            .updateMpvChapters(
              jsonEncode([
                {'title': 'Intro', 'time': 10.0},
                {'title': 'Part A', 'time': 100.0},
              ]),
              duration: Duration.zero,
            );
        container
            .read(provider.notifier)
            .updateDuration(const Duration(seconds: 1420));

        final plan = container.read(provider);
        expect(plan.opening?.source, SkipSegmentSource.mpvChapter);
        expect(plan.opening?.start, const Duration(seconds: 10));
        expect(plan.opening?.end, const Duration(seconds: 100));
        expect(plan.fallbackOpSpanSec, 90);
      },
    );

    test(
      'skips cloud lookup when subjectId <= 0 or episodeNumber is empty',
      () async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_op_span_400602': 88,
        });
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        final fakeMapper = _FakeMalMapper(52991);
        final fakeAniskip = _FakeAniskipApi(const []);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(fakeMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
          ],
        );
        addTearDown(container.dispose);

        final nullEpProvider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: null,
        );
        final sub1 = container.listen(nullEpProvider, (_, _) {});
        addTearDown(sub1.close);

        final zeroSubjectProvider = episodeSkipControllerProvider(
          subjectId: 0,
          episodeNumber: '1',
        );
        final sub2 = container.listen(zeroSubjectProvider, (_, _) {});
        addTearDown(sub2.close);

        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(container.read(nullEpProvider).fallbackOpSpanSec, 88);
        expect(fakeMapper.calls, 0);
        expect(fakeAniskip.calls, 0);
      },
    );

    test(
      'does not write 7-day negative MAL cache when AniListMalMapper throws GraphQL errors',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = PlaybackPreferencesStorage(prefs);
        final cacheRepo = SkipCacheRepository(db);
        final throwingMapper = _FakeMalMapper(null, shouldThrow: true);
        final fakeAniskip = _FakeAniskipApi(const []);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
            aniListMalMapperProvider.overrideWithValue(throwingMapper),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
            subjectDetailControllerProvider(
              subjectId: 400602,
            ).overrideWith(() => _StubSubjectDetailController(_frierenDetail)),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '1',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);

        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(throwingMapper.calls, 1);
        expect(fakeAniskip.calls, 0);
        expect(await cacheRepo.readMalId(400602), isNull);
      },
    );

    test(
      'applies cloud intervals in memory before saveSkipIntervals and ignores rejected setSubjectOpSpanSec futures',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final prefsStorage = _ThrowingPrefsStorage(prefs);
        final throwingSaveCache = _SaveThrowingSkipCacheRepository(db);
        await throwingSaveCache.saveMalId(400602, 52991);
        final fakeAniskip = _FakeAniskipApi(const [
          CloudSkipInterval(
            id: 'in-memory-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 30),
            end: Duration(seconds: 120),
            episodeLengthSec: 1420,
          ),
        ]);

        final container = ProviderContainer(
          overrides: [
            skipCacheRepositoryProvider.overrideWithValue(throwingSaveCache),
            aniskipApiProvider.overrideWithValue(fakeAniskip),
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => prefsStorage,
            ),
          ],
        );
        addTearDown(container.dispose);

        final provider = episodeSkipControllerProvider(
          subjectId: 400602,
          episodeNumber: '1',
        );
        final sub = container.listen(provider, (_, _) {});
        addTearDown(sub.close);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        container
            .read(provider.notifier)
            .updateDuration(const Duration(seconds: 1420));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final plan = container.read(provider);
        expect(plan.opening?.id, 'aniskip-in-memory-op');
        expect(plan.opening?.canAutoSkip, isTrue);
        expect(plan.fallbackOpSpanSec, 90);
      },
    );
  });

  testWidgets(
    'fails open in un-overridden ProviderContainer like widget test harnesses',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final provider = episodeSkipControllerProvider(
        subjectId: 42,
        episodeNumber: '1',
      );
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);

      await tester.pump(const Duration(milliseconds: 50));

      container
          .read(provider.notifier)
          .updateMpvChapters(
            jsonEncode([
              {'title': 'OP', 'time': 30.0},
              {'title': 'Part A', 'time': 120.0},
            ]),
            duration: const Duration(seconds: 1420),
          );
      await tester.pump();

      final plan = container.read(provider);
      expect(plan.opening?.source, SkipSegmentSource.mpvChapter);
      expect(plan.opening?.end, const Duration(seconds: 120));
      expect(plan.fallbackOpSpanSec, 90);
    },
  );
}
