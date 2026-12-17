// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'image_disk_cache.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(imageDiskCache)
final imageDiskCacheProvider = ImageDiskCacheProvider._();

final class ImageDiskCacheProvider
    extends $FunctionalProvider<ImageDiskCache, ImageDiskCache, ImageDiskCache>
    with $Provider<ImageDiskCache> {
  ImageDiskCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'imageDiskCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$imageDiskCacheHash();

  @$internal
  @override
  $ProviderElement<ImageDiskCache> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ImageDiskCache create(Ref ref) {
    return imageDiskCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ImageDiskCache value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ImageDiskCache>(value),
    );
  }
}

String _$imageDiskCacheHash() => r'cf969aad9dabcafa415e353bbadeb54ee91ca928';
