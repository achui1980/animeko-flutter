// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'subject_episode_progress_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
///
/// Dual-write / graceful-degradation strategy:
/// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
/// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
///    remote statuses onto local cache, and persists back to `SharedPreferences`
///    (silently falling back to local cache on network error).
/// 3. Mutations update local state + `SharedPreferences` optimistically, sync
///    to Bangumi when authenticated, and roll back both on remote failure.

@ProviderFor(SubjectEpisodeProgressController)
final subjectEpisodeProgressControllerProvider =
    SubjectEpisodeProgressControllerFamily._();

/// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
///
/// Dual-write / graceful-degradation strategy:
/// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
/// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
///    remote statuses onto local cache, and persists back to `SharedPreferences`
///    (silently falling back to local cache on network error).
/// 3. Mutations update local state + `SharedPreferences` optimistically, sync
///    to Bangumi when authenticated, and roll back both on remote failure.
final class SubjectEpisodeProgressControllerProvider
    extends
        $AsyncNotifierProvider<
          SubjectEpisodeProgressController,
          Map<int, EpisodeWatchStatus>
        > {
  /// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
  ///
  /// Dual-write / graceful-degradation strategy:
  /// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
  /// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
  ///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
  ///    remote statuses onto local cache, and persists back to `SharedPreferences`
  ///    (silently falling back to local cache on network error).
  /// 3. Mutations update local state + `SharedPreferences` optimistically, sync
  ///    to Bangumi when authenticated, and roll back both on remote failure.
  SubjectEpisodeProgressControllerProvider._({
    required SubjectEpisodeProgressControllerFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'subjectEpisodeProgressControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$subjectEpisodeProgressControllerHash();

  @override
  String toString() {
    return r'subjectEpisodeProgressControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  SubjectEpisodeProgressController create() =>
      SubjectEpisodeProgressController();

  @override
  bool operator ==(Object other) {
    return other is SubjectEpisodeProgressControllerProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$subjectEpisodeProgressControllerHash() =>
    r'fddf464372a2b81fe94af77abae2ad0a8ae33f65';

/// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
///
/// Dual-write / graceful-degradation strategy:
/// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
/// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
///    remote statuses onto local cache, and persists back to `SharedPreferences`
///    (silently falling back to local cache on network error).
/// 3. Mutations update local state + `SharedPreferences` optimistically, sync
///    to Bangumi when authenticated, and roll back both on remote failure.

final class SubjectEpisodeProgressControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          SubjectEpisodeProgressController,
          AsyncValue<Map<int, EpisodeWatchStatus>>,
          Map<int, EpisodeWatchStatus>,
          FutureOr<Map<int, EpisodeWatchStatus>>,
          int
        > {
  SubjectEpisodeProgressControllerFamily._()
    : super(
        retry: null,
        name: r'subjectEpisodeProgressControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
  ///
  /// Dual-write / graceful-degradation strategy:
  /// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
  /// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
  ///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
  ///    remote statuses onto local cache, and persists back to `SharedPreferences`
  ///    (silently falling back to local cache on network error).
  /// 3. Mutations update local state + `SharedPreferences` optimistically, sync
  ///    to Bangumi when authenticated, and roll back both on remote failure.

  SubjectEpisodeProgressControllerProvider call(int subjectId) =>
      SubjectEpisodeProgressControllerProvider._(
        argument: subjectId,
        from: this,
      );

  @override
  String toString() => r'subjectEpisodeProgressControllerProvider';
}

/// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
///
/// Dual-write / graceful-degradation strategy:
/// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
/// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
///    remote statuses onto local cache, and persists back to `SharedPreferences`
///    (silently falling back to local cache on network error).
/// 3. Mutations update local state + `SharedPreferences` optimistically, sync
///    to Bangumi when authenticated, and roll back both on remote failure.

abstract class _$SubjectEpisodeProgressController
    extends $AsyncNotifier<Map<int, EpisodeWatchStatus>> {
  late final _$args = ref.$arg as int;
  int get subjectId => _$args;

  FutureOr<Map<int, EpisodeWatchStatus>> build(int subjectId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<Map<int, EpisodeWatchStatus>>,
              Map<int, EpisodeWatchStatus>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<Map<int, EpisodeWatchStatus>>,
                Map<int, EpisodeWatchStatus>
              >,
              AsyncValue<Map<int, EpisodeWatchStatus>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
