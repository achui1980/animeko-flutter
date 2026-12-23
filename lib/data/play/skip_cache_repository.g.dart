// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'skip_cache_repository.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(skipCacheRepository)
final skipCacheRepositoryProvider = SkipCacheRepositoryProvider._();

final class SkipCacheRepositoryProvider
    extends
        $FunctionalProvider<
          SkipCacheRepository,
          SkipCacheRepository,
          SkipCacheRepository
        >
    with $Provider<SkipCacheRepository> {
  SkipCacheRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'skipCacheRepositoryProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$skipCacheRepositoryHash();

  @$internal
  @override
  $ProviderElement<SkipCacheRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SkipCacheRepository create(Ref ref) {
    return skipCacheRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SkipCacheRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SkipCacheRepository>(value),
    );
  }
}

String _$skipCacheRepositoryHash() =>
    r'3bf706c0d8ed29847e0ea43a91bc44d8a3a8c211';
