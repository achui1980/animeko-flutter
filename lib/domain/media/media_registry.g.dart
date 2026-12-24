// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_registry.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(allMediaSources)
final allMediaSourcesProvider = AllMediaSourcesProvider._();

final class AllMediaSourcesProvider
    extends
        $FunctionalProvider<
          List<MediaSource>,
          List<MediaSource>,
          List<MediaSource>
        >
    with $Provider<List<MediaSource>> {
  AllMediaSourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'allMediaSourcesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$allMediaSourcesHash();

  @$internal
  @override
  $ProviderElement<List<MediaSource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<MediaSource> create(Ref ref) {
    return allMediaSources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<MediaSource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<MediaSource>>(value),
    );
  }
}

String _$allMediaSourcesHash() => r'7fa5e463e193318e030838ceb7b08e8be95bcb7b';

@ProviderFor(mediaSources)
final mediaSourcesProvider = MediaSourcesProvider._();

final class MediaSourcesProvider
    extends
        $FunctionalProvider<
          List<MediaSource>,
          List<MediaSource>,
          List<MediaSource>
        >
    with $Provider<List<MediaSource>> {
  MediaSourcesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mediaSourcesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mediaSourcesHash();

  @$internal
  @override
  $ProviderElement<List<MediaSource>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<MediaSource> create(Ref ref) {
    return mediaSources(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<MediaSource> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<MediaSource>>(value),
    );
  }
}

String _$mediaSourcesHash() => r'dd790e4b2ac7e41de43b47d1d03e9f98ccedd877';
