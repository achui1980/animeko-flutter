// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'anilist_mal_mapper.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(aniListMalMapper)
final aniListMalMapperProvider = AniListMalMapperProvider._();

final class AniListMalMapperProvider
    extends
        $FunctionalProvider<
          AniListMalMapper,
          AniListMalMapper,
          AniListMalMapper
        >
    with $Provider<AniListMalMapper> {
  AniListMalMapperProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aniListMalMapperProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aniListMalMapperHash();

  @$internal
  @override
  $ProviderElement<AniListMalMapper> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AniListMalMapper create(Ref ref) {
    return aniListMalMapper(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AniListMalMapper value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AniListMalMapper>(value),
    );
  }
}

String _$aniListMalMapperHash() => r'e5a7f48eecc6a3f67b195083d52efe65d273f5ff';
