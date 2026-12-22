// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'season_guide_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Clock provider for deterministic testing of current-season selection.

@ProviderFor(seasonNowClock)
final seasonNowClockProvider = SeasonNowClockProvider._();

/// Clock provider for deterministic testing of current-season selection.

final class SeasonNowClockProvider
    extends
        $FunctionalProvider<
          DateTime Function(),
          DateTime Function(),
          DateTime Function()
        >
    with $Provider<DateTime Function()> {
  /// Clock provider for deterministic testing of current-season selection.
  SeasonNowClockProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'seasonNowClockProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$seasonNowClockHash();

  @$internal
  @override
  $ProviderElement<DateTime Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DateTime Function() create(Ref ref) {
    return seasonNowClock(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime Function()>(value),
    );
  }
}

String _$seasonNowClockHash() => r'5f9e8b1745b8c4b54aff82d8d606e5278ac4644f';

@ProviderFor(SeasonGuideController)
final seasonGuideControllerProvider = SeasonGuideControllerProvider._();

final class SeasonGuideControllerProvider
    extends $AsyncNotifierProvider<SeasonGuideController, SeasonGuideState> {
  SeasonGuideControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'seasonGuideControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$seasonGuideControllerHash();

  @$internal
  @override
  SeasonGuideController create() => SeasonGuideController();
}

String _$seasonGuideControllerHash() =>
    r'4f1a561d0a98be32e3bf3d16d40efb5d05f232b4';

abstract class _$SeasonGuideController
    extends $AsyncNotifier<SeasonGuideState> {
  FutureOr<SeasonGuideState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<SeasonGuideState>, SeasonGuideState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<SeasonGuideState>, SeasonGuideState>,
              AsyncValue<SeasonGuideState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
