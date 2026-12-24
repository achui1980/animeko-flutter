// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dlna_cast_engine.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(dlnaCastEngine)
final dlnaCastEngineProvider = DlnaCastEngineProvider._();

final class DlnaCastEngineProvider
    extends $FunctionalProvider<DlnaCastEngine, DlnaCastEngine, DlnaCastEngine>
    with $Provider<DlnaCastEngine> {
  DlnaCastEngineProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dlnaCastEngineProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dlnaCastEngineHash();

  @$internal
  @override
  $ProviderElement<DlnaCastEngine> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DlnaCastEngine create(Ref ref) {
    return dlnaCastEngine(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DlnaCastEngine value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DlnaCastEngine>(value),
    );
  }
}

String _$dlnaCastEngineHash() => r'8a27f09b1ee09919a26c9853c4d1320539226098';
