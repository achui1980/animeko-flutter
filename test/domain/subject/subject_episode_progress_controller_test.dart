import 'dart:async';
import 'dart:convert';

import 'package:animeko_flutter/data/auth/bangumi_oauth_models.dart';
import 'package:animeko_flutter/data/auth/secure_token_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/domain/subject/subject_episode_progress_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockBangumiEpisodeCollectionApi extends Mock
    implements BangumiEpisodeCollectionApi {}

class MockSecureTokenStorage extends Mock implements SecureTokenStorage {}

StoredSession _sessionWithToken(String? bangumiToken) => StoredSession(
  userId: 'user-1',
  tokens: AniTokens(
    accessToken: 'ani-access',
    refreshToken: 'ani-refresh',
    expiresAtMillis: 9999999999999,
    bangumiAccessToken: bangumiToken,
  ),
);

void main() {
  late MockBangumiEpisodeCollectionApi api;
  late MockSecureTokenStorage tokenStorage;

  setUpAll(() {
    registerFallbackValue(EpisodeWatchStatus.unwatched);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = MockBangumiEpisodeCollectionApi();
    tokenStorage = MockSecureTokenStorage();
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        bangumiEpisodeCollectionApiProvider.overrideWithValue(api),
        secureTokenStorageProvider.overrideWithValue(tokenStorage),
      ],
      retry: (retryCount, error) => null,
    );
    addTearDown(container.dispose);
    return container;
  }

  group('build', () {
    test(
      'returns local cached progress without calling Bangumi API when unauthenticated',
      () async {
        SharedPreferences.setMockInitialValues({
          'episodeProgress:42': jsonEncode({'101': 2, '102': 1}),
        });
        when(() => tokenStorage.readSession()).thenAnswer((_) async => null);

        final container = makeContainer();
        final result = await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        expect(result, {
          101: EpisodeWatchStatus.watched,
          102: EpisodeWatchStatus.wish,
        });
        verifyNever(
          () => api.getSubjectEpisodeStatuses(
            any(),
            bangumiAccessToken: any(named: 'bangumiAccessToken'),
          ),
        );
      },
    );

    test(
      'fetches Bangumi statuses, merges with local cache, and persists back when token exists',
      () async {
        SharedPreferences.setMockInitialValues({
          'episodeProgress:42': jsonEncode({'100': 2, '101': 2, '102': 1}),
        });
        when(
          () => tokenStorage.readSession(),
        ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
        when(
          () =>
              api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
        ).thenAnswer(
          (_) async => {
            101: EpisodeWatchStatus.unwatched,
            102: EpisodeWatchStatus.watched,
            103: EpisodeWatchStatus.dropped,
          },
        );

        final container = makeContainer();
        final result = await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        expect(result, {
          100: EpisodeWatchStatus.watched,
          102: EpisodeWatchStatus.watched,
          103: EpisodeWatchStatus.dropped,
        });

        final prefs = await SharedPreferences.getInstance();
        final saved =
            jsonDecode(prefs.getString('episodeProgress:42')!)
                as Map<String, dynamic>;
        expect(saved, {'100': 2, '102': 2, '103': 3});
      },
    );

    test(
      'silently falls back to local cache when remote Bangumi fetch fails',
      () async {
        SharedPreferences.setMockInitialValues({
          'episodeProgress:42': jsonEncode({'101': 2}),
        });
        when(
          () => tokenStorage.readSession(),
        ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
        when(
          () =>
              api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
        ).thenThrow(Exception('network timeout'));

        final container = makeContainer();
        final result = await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        expect(result, {101: EpisodeWatchStatus.watched});
      },
    );
  });

  group('setEpisodeStatus', () {
    test(
      'updates local state and SharedPreferences offline when no Bangumi token exists',
      () async {
        when(() => tokenStorage.readSession()).thenAnswer((_) async => null);

        final container = makeContainer();
        final sub = container.listen(
          subjectEpisodeProgressControllerProvider(42),
          (_, _) {},
        );
        addTearDown(sub.close);

        await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        final notifier = container.read(
          subjectEpisodeProgressControllerProvider(42).notifier,
        );
        await notifier.setEpisodeStatus(101, EpisodeWatchStatus.watched);

        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          {101: EpisodeWatchStatus.watched},
        );

        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString('episodeProgress:42')!), {'101': 2});

        await notifier.setEpisodeStatus(101, EpisodeWatchStatus.unwatched);
        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          isEmpty,
        );
        expect(jsonDecode(prefs.getString('episodeProgress:42')!), isEmpty);
        verifyNever(
          () => api.putEpisodeStatus(
            any(),
            any(),
            bangumiAccessToken: any(named: 'bangumiAccessToken'),
          ),
        );
      },
    );

    test(
      'updates optimistically before PUT completes and rolls back state + cache on failure',
      () async {
        SharedPreferences.setMockInitialValues({
          'episodeProgress:42': jsonEncode({'101': 1}),
        });
        when(
          () => tokenStorage.readSession(),
        ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
        when(
          () =>
              api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
        ).thenAnswer((_) async => {101: EpisodeWatchStatus.wish});

        final putCompleter = Completer<void>();
        when(
          () => api.putEpisodeStatus(
            101,
            EpisodeWatchStatus.watched,
            bangumiAccessToken: 'bgm-tok',
          ),
        ).thenAnswer((_) => putCompleter.future);

        final container = makeContainer();
        final sub = container.listen(
          subjectEpisodeProgressControllerProvider(42),
          (_, _) {},
        );
        addTearDown(sub.close);

        await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        final future = container
            .read(subjectEpisodeProgressControllerProvider(42).notifier)
            .setEpisodeStatus(101, EpisodeWatchStatus.watched);

        // Pump microtasks so optimistic write happens before remote resolves.
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          {101: EpisodeWatchStatus.watched},
        );

        putCompleter.completeError(Exception('500 error'));
        await expectLater(future, throwsException);

        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          {101: EpisodeWatchStatus.wish},
        );
        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString('episodeProgress:42')!), {'101': 1});
      },
    );
  });

  group('markWatchedUpTo', () {
    test(
      'batch-marks all non-watched episodes up to target in one PATCH call',
      () async {
        when(
          () => tokenStorage.readSession(),
        ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
        when(
          () =>
              api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
        ).thenAnswer(
          (_) async => {
            101: EpisodeWatchStatus.watched,
            102: EpisodeWatchStatus.wish,
          },
        );
        when(
          () => api.patchBatchEpisodeStatus(
            42,
            [102, 103],
            EpisodeWatchStatus.watched,
            bangumiAccessToken: 'bgm-tok',
          ),
        ).thenAnswer((_) async {});

        final container = makeContainer();
        final sub = container.listen(
          subjectEpisodeProgressControllerProvider(42),
          (_, _) {},
        );
        addTearDown(sub.close);

        await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        await container
            .read(subjectEpisodeProgressControllerProvider(42).notifier)
            .markWatchedUpTo(103, [101, 102, 103, 104]);

        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          {
            101: EpisodeWatchStatus.watched,
            102: EpisodeWatchStatus.watched,
            103: EpisodeWatchStatus.watched,
          },
        );
        verify(
          () => api.patchBatchEpisodeStatus(
            42,
            [102, 103],
            EpisodeWatchStatus.watched,
            bangumiAccessToken: 'bgm-tok',
          ),
        ).called(1);
      },
    );

    test('rolls back state and cache when batch PATCH fails', () async {
      when(
        () => tokenStorage.readSession(),
      ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
      when(
        () => api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
      ).thenAnswer((_) async => {101: EpisodeWatchStatus.watched});
      when(
        () => api.patchBatchEpisodeStatus(
          42,
          [102, 103],
          EpisodeWatchStatus.watched,
          bangumiAccessToken: 'bgm-tok',
        ),
      ).thenThrow(Exception('patch failed'));

      final container = makeContainer();
      final sub = container.listen(
        subjectEpisodeProgressControllerProvider(42),
        (_, _) {},
      );
      addTearDown(sub.close);

      await container.read(subjectEpisodeProgressControllerProvider(42).future);

      await expectLater(
        container
            .read(subjectEpisodeProgressControllerProvider(42).notifier)
            .markWatchedUpTo(103, [101, 102, 103]),
        throwsException,
      );

      expect(
        container.read(subjectEpisodeProgressControllerProvider(42)).value,
        {101: EpisodeWatchStatus.watched},
      );
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('episodeProgress:42')!), {'101': 2});
    });
  });

  group('markWatchedAuto', () {
    test(
      'marks unwatched episode as watched and skips when already watched',
      () async {
        when(
          () => tokenStorage.readSession(),
        ).thenAnswer((_) async => _sessionWithToken('bgm-tok'));
        when(
          () =>
              api.getSubjectEpisodeStatuses(42, bangumiAccessToken: 'bgm-tok'),
        ).thenAnswer((_) async => {101: EpisodeWatchStatus.watched});
        when(
          () => api.putEpisodeStatus(
            102,
            EpisodeWatchStatus.watched,
            bangumiAccessToken: 'bgm-tok',
          ),
        ).thenAnswer((_) async {});

        final container = makeContainer();
        final sub = container.listen(
          subjectEpisodeProgressControllerProvider(42),
          (_, _) {},
        );
        addTearDown(sub.close);

        await container.read(
          subjectEpisodeProgressControllerProvider(42).future,
        );

        final notifier = container.read(
          subjectEpisodeProgressControllerProvider(42).notifier,
        );

        // Already watched -> no-op, no network call.
        await notifier.markWatchedAuto(101);
        verifyNever(
          () => api.putEpisodeStatus(
            101,
            any(),
            bangumiAccessToken: any(named: 'bangumiAccessToken'),
          ),
        );

        // Unwatched -> marks watched + syncs to Bangumi.
        await notifier.markWatchedAuto(102);
        expect(
          container.read(subjectEpisodeProgressControllerProvider(42)).value,
          {101: EpisodeWatchStatus.watched, 102: EpisodeWatchStatus.watched},
        );
        verify(
          () => api.putEpisodeStatus(
            102,
            EpisodeWatchStatus.watched,
            bangumiAccessToken: 'bgm-tok',
          ),
        ).called(1);
      },
    );
  });
}
