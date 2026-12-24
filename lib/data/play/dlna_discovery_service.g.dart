// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dlna_discovery_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(dlnaDiscoveryService)
final dlnaDiscoveryServiceProvider = DlnaDiscoveryServiceProvider._();

final class DlnaDiscoveryServiceProvider
    extends
        $FunctionalProvider<
          DlnaDiscoveryService,
          DlnaDiscoveryService,
          DlnaDiscoveryService
        >
    with $Provider<DlnaDiscoveryService> {
  DlnaDiscoveryServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dlnaDiscoveryServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dlnaDiscoveryServiceHash();

  @$internal
  @override
  $ProviderElement<DlnaDiscoveryService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DlnaDiscoveryService create(Ref ref) {
    return dlnaDiscoveryService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DlnaDiscoveryService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DlnaDiscoveryService>(value),
    );
  }
}

String _$dlnaDiscoveryServiceHash() =>
    r'bb3e54a2aed92a7a8fa0b9100e1fb4a47466e216';
