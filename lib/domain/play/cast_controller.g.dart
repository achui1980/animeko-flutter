// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cast_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Unifies AirPlay ([airPlayCastChannelProvider]) and DLNA
/// ([dlnaCastEngineProvider]) lifecycle events and remote playback controls
/// behind a single [CastState] state machine for `PlayerScreen`.

@ProviderFor(CastController)
final castControllerProvider = CastControllerProvider._();

/// Unifies AirPlay ([airPlayCastChannelProvider]) and DLNA
/// ([dlnaCastEngineProvider]) lifecycle events and remote playback controls
/// behind a single [CastState] state machine for `PlayerScreen`.
final class CastControllerProvider
    extends $NotifierProvider<CastController, CastState> {
  /// Unifies AirPlay ([airPlayCastChannelProvider]) and DLNA
  /// ([dlnaCastEngineProvider]) lifecycle events and remote playback controls
  /// behind a single [CastState] state machine for `PlayerScreen`.
  CastControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'castControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$castControllerHash();

  @$internal
  @override
  CastController create() => CastController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CastState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CastState>(value),
    );
  }
}

String _$castControllerHash() => r'e3c66543431f88d362312969d69c854a4374f868';

/// Unifies AirPlay ([airPlayCastChannelProvider]) and DLNA
/// ([dlnaCastEngineProvider]) lifecycle events and remote playback controls
/// behind a single [CastState] state machine for `PlayerScreen`.

abstract class _$CastController extends $Notifier<CastState> {
  CastState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<CastState, CastState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CastState, CastState>,
              CastState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
