// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'wakelock_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(wakelockService)
final wakelockServiceProvider = WakelockServiceProvider._();

final class WakelockServiceProvider
    extends
        $FunctionalProvider<WakelockService, WakelockService, WakelockService>
    with $Provider<WakelockService> {
  WakelockServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'wakelockServiceProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$wakelockServiceHash();

  @$internal
  @override
  $ProviderElement<WakelockService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WakelockService create(Ref ref) {
    return wakelockService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WakelockService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WakelockService>(value),
    );
  }
}

String _$wakelockServiceHash() => r'0f463a8f65894ae3266e040658ba0ebf7daebd84';
