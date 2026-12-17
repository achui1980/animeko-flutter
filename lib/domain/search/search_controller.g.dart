// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Delay before firing a search after the last keystroke. Overridden to
/// [Duration.zero] in tests so debounced searches run instantly.

@ProviderFor(searchDebounceDuration)
final searchDebounceDurationProvider = SearchDebounceDurationProvider._();

/// Delay before firing a search after the last keystroke. Overridden to
/// [Duration.zero] in tests so debounced searches run instantly.

final class SearchDebounceDurationProvider
    extends $FunctionalProvider<Duration, Duration, Duration>
    with $Provider<Duration> {
  /// Delay before firing a search after the last keystroke. Overridden to
  /// [Duration.zero] in tests so debounced searches run instantly.
  SearchDebounceDurationProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchDebounceDurationProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchDebounceDurationHash();

  @$internal
  @override
  $ProviderElement<Duration> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Duration create(Ref ref) {
    return searchDebounceDuration(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Duration value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Duration>(value),
    );
  }
}

String _$searchDebounceDurationHash() =>
    r'7905ef96065cb4913fa1ae7e2d617b5eca763d71';

/// Streams the user's recent search history ordered newest-first.

@ProviderFor(recentSearchHistory)
final recentSearchHistoryProvider = RecentSearchHistoryProvider._();

/// Streams the user's recent search history ordered newest-first.

final class RecentSearchHistoryProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<SearchHistoryEntry>>,
          List<SearchHistoryEntry>,
          Stream<List<SearchHistoryEntry>>
        >
    with
        $FutureModifier<List<SearchHistoryEntry>>,
        $StreamProvider<List<SearchHistoryEntry>> {
  /// Streams the user's recent search history ordered newest-first.
  RecentSearchHistoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recentSearchHistoryProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recentSearchHistoryHash();

  @$internal
  @override
  $StreamProviderElement<List<SearchHistoryEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<SearchHistoryEntry>> create(Ref ref) {
    return recentSearchHistory(ref);
  }
}

String _$recentSearchHistoryHash() =>
    r'75da4c9d47572587090637362dc38cb3f6840ab2';

@ProviderFor(SearchController)
final searchControllerProvider = SearchControllerProvider._();

final class SearchControllerProvider
    extends $AsyncNotifierProvider<SearchController, SearchState> {
  SearchControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchControllerHash();

  @$internal
  @override
  SearchController create() => SearchController();
}

String _$searchControllerHash() => r'6ad2e90f3a1ce2e90f26aa9979f18398ac9323f2';

abstract class _$SearchController extends $AsyncNotifier<SearchState> {
  FutureOr<SearchState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<SearchState>, SearchState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<SearchState>, SearchState>,
              AsyncValue<SearchState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
