// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lan_cast_proxy_server.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(lanCastProxyServer)
final lanCastProxyServerProvider = LanCastProxyServerProvider._();

final class LanCastProxyServerProvider
    extends
        $FunctionalProvider<
          LanCastProxyServer,
          LanCastProxyServer,
          LanCastProxyServer
        >
    with $Provider<LanCastProxyServer> {
  LanCastProxyServerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lanCastProxyServerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lanCastProxyServerHash();

  @$internal
  @override
  $ProviderElement<LanCastProxyServer> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LanCastProxyServer create(Ref ref) {
    return lanCastProxyServer(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LanCastProxyServer value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LanCastProxyServer>(value),
    );
  }
}

String _$lanCastProxyServerHash() =>
    r'b32659113adebf33a622bbc107f005e819f1418e';
