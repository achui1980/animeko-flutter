// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'watching_collection_progress_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Clock provider for deterministic testing of aired-episode calculation.

@ProviderFor(watchingProgressNow)
final watchingProgressNowProvider = WatchingProgressNowProvider._();

/// Clock provider for deterministic testing of aired-episode calculation.

final class WatchingProgressNowProvider
    extends
        $FunctionalProvider<
          DateTime Function(),
          DateTime Function(),
          DateTime Function()
        >
    with $Provider<DateTime Function()> {
  /// Clock provider for deterministic testing of aired-episode calculation.
  WatchingProgressNowProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'watchingProgressNowProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$watchingProgressNowHash();

  @$internal
  @override
  $ProviderElement<DateTime Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DateTime Function() create(Ref ref) {
    return watchingProgressNow(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime Function()>(value),
    );
  }
}

String _$watchingProgressNowHash() =>
    r'c24894a5612fdd0a565aa99e938f264c78e9bc9c';

@ProviderFor(_watchingProgressCache)
final _watchingProgressCacheProvider = _WatchingProgressCacheProvider._();

final class _WatchingProgressCacheProvider
    extends
        $FunctionalProvider<
          Map<int, WatchingSubjectProgress>,
          Map<int, WatchingSubjectProgress>,
          Map<int, WatchingSubjectProgress>
        >
    with $Provider<Map<int, WatchingSubjectProgress>> {
  _WatchingProgressCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'_watchingProgressCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$_watchingProgressCacheHash();

  @$internal
  @override
  $ProviderElement<Map<int, WatchingSubjectProgress>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Map<int, WatchingSubjectProgress> create(Ref ref) {
    return _watchingProgressCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<int, WatchingSubjectProgress> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<int, WatchingSubjectProgress>>(
        value,
      ),
    );
  }
}

String _$_watchingProgressCacheHash() =>
    r'3b704c1a5219fb561627addfad079e611d45fd47';

@ProviderFor(_watchingProgressSemaphore)
final _watchingProgressSemaphoreProvider =
    _WatchingProgressSemaphoreProvider._();

final class _WatchingProgressSemaphoreProvider
    extends
        $FunctionalProvider<_AsyncSemaphore, _AsyncSemaphore, _AsyncSemaphore>
    with $Provider<_AsyncSemaphore> {
  _WatchingProgressSemaphoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'_watchingProgressSemaphoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$_watchingProgressSemaphoreHash();

  @$internal
  @override
  $ProviderElement<_AsyncSemaphore> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  _AsyncSemaphore create(Ref ref) {
    return _watchingProgressSemaphore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(_AsyncSemaphore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<_AsyncSemaphore>(value),
    );
  }
}

String _$_watchingProgressSemaphoreHash() =>
    r'a389b1deffe6fa80184f240970e005b87cd2fe97';

/// Resolves watching progress, unwatched aired count, and next episode for
/// [subjectId] using bounded concurrency and an in-memory per-container cache.

@ProviderFor(watchingSubjectProgress)
final watchingSubjectProgressProvider = WatchingSubjectProgressFamily._();

/// Resolves watching progress, unwatched aired count, and next episode for
/// [subjectId] using bounded concurrency and an in-memory per-container cache.

final class WatchingSubjectProgressProvider
    extends
        $FunctionalProvider<
          AsyncValue<WatchingSubjectProgress?>,
          WatchingSubjectProgress?,
          FutureOr<WatchingSubjectProgress?>
        >
    with
        $FutureModifier<WatchingSubjectProgress?>,
        $FutureProvider<WatchingSubjectProgress?> {
  /// Resolves watching progress, unwatched aired count, and next episode for
  /// [subjectId] using bounded concurrency and an in-memory per-container cache.
  WatchingSubjectProgressProvider._({
    required WatchingSubjectProgressFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'watchingSubjectProgressProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$watchingSubjectProgressHash();

  @override
  String toString() {
    return r'watchingSubjectProgressProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<WatchingSubjectProgress?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<WatchingSubjectProgress?> create(Ref ref) {
    final argument = this.argument as int;
    return watchingSubjectProgress(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is WatchingSubjectProgressProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$watchingSubjectProgressHash() =>
    r'504a40daa78257a9d7929d6b12a6a4bda0ebe15b';

/// Resolves watching progress, unwatched aired count, and next episode for
/// [subjectId] using bounded concurrency and an in-memory per-container cache.

final class WatchingSubjectProgressFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<WatchingSubjectProgress?>, int> {
  WatchingSubjectProgressFamily._()
    : super(
        retry: null,
        name: r'watchingSubjectProgressProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resolves watching progress, unwatched aired count, and next episode for
  /// [subjectId] using bounded concurrency and an in-memory per-container cache.

  WatchingSubjectProgressProvider call(int subjectId) =>
      WatchingSubjectProgressProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'watchingSubjectProgressProvider';
}
