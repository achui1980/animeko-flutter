// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bangumi_episode_collection_api.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(bangumiEpisodeCollectionApi)
final bangumiEpisodeCollectionApiProvider =
    BangumiEpisodeCollectionApiProvider._();

final class BangumiEpisodeCollectionApiProvider
    extends
        $FunctionalProvider<
          BangumiEpisodeCollectionApi,
          BangumiEpisodeCollectionApi,
          BangumiEpisodeCollectionApi
        >
    with $Provider<BangumiEpisodeCollectionApi> {
  BangumiEpisodeCollectionApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bangumiEpisodeCollectionApiProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bangumiEpisodeCollectionApiHash();

  @$internal
  @override
  $ProviderElement<BangumiEpisodeCollectionApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  BangumiEpisodeCollectionApi create(Ref ref) {
    return bangumiEpisodeCollectionApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BangumiEpisodeCollectionApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BangumiEpisodeCollectionApi>(value),
    );
  }
}

String _$bangumiEpisodeCollectionApiHash() =>
    r'6bc3c90c38209f3d16fbc13e8344c87b094ee7bb';
