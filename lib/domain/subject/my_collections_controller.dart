import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/collection_type.dart';
import '../../data/subject/subject_api.dart';
import '../../data/subject/subject_image_cache_repository.dart';
import '../../data/subject/subject_models.dart';

part 'my_collections_controller.g.dart';

const _pageSize = 20;
const _maxCoverConcurrency = 3;

/// The loaded slice of the "My Collection" list plus whether another
/// page might still be available. [hasMore] uses the standard
/// "short page = last page" heuristic -- a fetched page with fewer
/// items than [_pageSize] means there's nothing left to load. This
/// doesn't require trusting [PaginatedCollections.total]'s exact
/// semantics against the real server (see the NOTE on that class).
///
/// [imageUrls] is a locally-cached `subjectId -> imageUrl` lookup (see
/// `SubjectImageCacheRepository`) -- `GET /v2/subjects/list` itself
/// never returns an image field (see `MyCollectionSubject`'s doc
/// comment), so this is the only source of cover images for this page.
/// A subject with no entry here has never been collected/re-collected
/// via the detail page's collection buttons while its image URL was
/// known (design doc "范围外").
class MyCollectionsPage {
  const MyCollectionsPage({
    required this.items,
    required this.hasMore,
    this.imageUrls = const {},
  });

  final List<MyCollectionSubject> items;
  final bool hasMore;
  final Map<int, String> imageUrls;
}

/// Backs the "My Collection" library page (Task 11), one instance per
/// segmented-control tab. `type: null` fetches all 5 states -- the UI
/// itself always passes a concrete [CollectionType] (one per tab), but
/// this controller doesn't require that.
@riverpod
class MyCollectionsController extends _$MyCollectionsController {
  final Set<int> _backfillAttemptedIds = <int>{};

  @override
  Future<MyCollectionsPage> build({required CollectionType? type}) async {
    _backfillAttemptedIds.clear();
    final page = await ref
        .watch(subjectApiProvider)
        .getMyCollections(type: type, offset: 0, limit: _pageSize);
    final imageUrls = await _imageUrlsFor(page.items);
    final result = MyCollectionsPage(
      items: page.items,
      hasMore: page.items.length >= _pageSize,
      imageUrls: imageUrls,
    );
    unawaited(
      Future.microtask(() => _backfillMissingCovers(page.items, imageUrls)),
    );
    return result;
  }

  /// Fetches the next page (offset = current list length) and appends
  /// it. No pull-to-refresh (design doc, YAGNI) -- leaving and
  /// re-entering the page re-runs [build] instead.
  Future<void> loadMore() async {
    final current = await future;
    final page = await ref
        .read(subjectApiProvider)
        .getMyCollections(
          type: type,
          offset: current.items.length,
          limit: _pageSize,
        );
    final newImageUrls = await _imageUrlsFor(page.items);
    final mergedImageUrls = {...current.imageUrls, ...newImageUrls};
    state = AsyncData(
      MyCollectionsPage(
        items: [...current.items, ...page.items],
        hasMore: page.items.length >= _pageSize,
        imageUrls: mergedImageUrls,
      ),
    );
    unawaited(_backfillMissingCovers(page.items, mergedImageUrls));
  }

  /// Updates [subjectId]'s collection status to [targetType] and invalidates
  /// both the current tab and [targetType] caches so neither list stays stale.
  /// Rethrows API errors so the UI can surface a failure message.
  Future<void> updateSubjectStatus(
    int subjectId,
    CollectionType targetType,
  ) async {
    final link = ref.keepAlive();
    try {
      await ref
          .read(subjectApiProvider)
          .updateCollection(subjectId, collectionType: targetType);
      if (!ref.mounted) return;
      if (targetType != type) {
        ref.invalidate(myCollectionsControllerProvider(type: targetType));
      }
      if (type != null) {
        ref.invalidate(myCollectionsControllerProvider(type: null));
      }
      ref.invalidateSelf();
    } finally {
      link.close();
    }
  }

  /// Removes [subjectId] from the user's collection and refreshes the current
  /// tab cache. Rethrows API errors so the UI can surface a failure message.
  Future<void> removeSubject(int subjectId) async {
    final link = ref.keepAlive();
    try {
      await ref.read(subjectApiProvider).deleteCollection(subjectId);
      if (!ref.mounted) return;
      if (type != null) {
        ref.invalidate(myCollectionsControllerProvider(type: null));
      }
      ref.invalidateSelf();
    } finally {
      link.close();
    }
  }

  Future<void> _backfillMissingCovers(
    List<MyCollectionSubject> items,
    Map<int, String> knownUrls,
  ) async {
    if (!ref.mounted) return;
    final pendingIds = <int>[];
    for (final item in items) {
      final id = item.subjectId;
      final existing = knownUrls[id];
      if (existing != null && existing.isNotEmpty) continue;
      if (_backfillAttemptedIds.add(id)) {
        pendingIds.add(id);
      }
    }
    if (pendingIds.isEmpty) return;

    var nextIndex = 0;
    Future<void> worker() async {
      while (ref.mounted && nextIndex < pendingIds.length) {
        final subjectId = pendingIds[nextIndex++];
        String? coverUrl;
        try {
          coverUrl = await ref
              .read(bangumiEpisodeCollectionApiProvider)
              .getSubjectCoverUrl(subjectId);
        } catch (_) {
          coverUrl = null;
        }
        if (!ref.mounted || coverUrl == null || coverUrl.isEmpty) {
          continue;
        }
        try {
          await ref
              .read(subjectImageCacheRepositoryProvider)
              .save(subjectId, coverUrl);
        } catch (_) {
          // Best-effort persistence: still update in-memory UI state.
        }
        if (!ref.mounted) return;
        final current = state.value;
        if (current != null && current.imageUrls[subjectId] != coverUrl) {
          state = AsyncData(
            MyCollectionsPage(
              items: current.items,
              hasMore: current.hasMore,
              imageUrls: {...current.imageUrls, subjectId: coverUrl},
            ),
          );
        }
      }
    }

    final workerCount = pendingIds.length < _maxCoverConcurrency
        ? pendingIds.length
        : _maxCoverConcurrency;
    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
  }

  /// Best-effort: a local Drift read failure here (e.g. a disk error) must
  /// never fail the whole page load just to show cover images, which are
  /// non-critical enrichment on top of the always-authoritative remote
  /// list. Mirrors the write path's best-effort handling in
  /// `SubjectCollectionController.setCollectionType`.
  Future<Map<int, String>> _imageUrlsFor(
    List<MyCollectionSubject> items,
  ) async {
    try {
      // `.toList()`: mocktail's exact-argument matcher (`DeepCollectionEquality`)
      // only does element-wise comparison when both sides are `List`s -- a lazy
      // `Iterable` actual argument against a `List`-literal stub (e.g.
      // `when(() => imageCacheRepo.getFor([1]))`) falls through to the `any()`
      // catch-all instead of matching. Materializing to a `List` here also
      // avoids passing a lazy iterable across the repository boundary, which
      // is good practice regardless of the test-tooling reason.
      return await ref
          .read(subjectImageCacheRepositoryProvider)
          .getFor(items.map((item) => item.subjectId).toList());
    } catch (_) {
      return {};
    }
  }
}
