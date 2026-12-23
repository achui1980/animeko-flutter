// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'aniskip_api.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(aniskipApi)
final aniskipApiProvider = AniskipApiProvider._();

final class AniskipApiProvider
    extends $FunctionalProvider<AniskipApi, AniskipApi, AniskipApi>
    with $Provider<AniskipApi> {
  AniskipApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'aniskipApiProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$aniskipApiHash();

  @$internal
  @override
  $ProviderElement<AniskipApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AniskipApi create(Ref ref) {
    return aniskipApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AniskipApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AniskipApi>(value),
    );
  }
}

String _$aniskipApiHash() => r'78eef611d42e3ed0a0414d00247c53b12af5991b';
