// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rankings_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Clock provider for deterministic testing of ranking year chips.

@ProviderFor(rankingsNowClock)
final rankingsNowClockProvider = RankingsNowClockProvider._();

/// Clock provider for deterministic testing of ranking year chips.

final class RankingsNowClockProvider
    extends
        $FunctionalProvider<
          DateTime Function(),
          DateTime Function(),
          DateTime Function()
        >
    with $Provider<DateTime Function()> {
  /// Clock provider for deterministic testing of ranking year chips.
  RankingsNowClockProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'rankingsNowClockProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$rankingsNowClockHash();

  @$internal
  @override
  $ProviderElement<DateTime Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DateTime Function() create(Ref ref) {
    return rankingsNowClock(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime Function()>(value),
    );
  }
}

String _$rankingsNowClockHash() => r'0725763ca881ed4866de452c0747d4b639e49ceb';

@ProviderFor(RankingsController)
final rankingsControllerProvider = RankingsControllerProvider._();

final class RankingsControllerProvider
    extends $AsyncNotifierProvider<RankingsController, RankingsState> {
  RankingsControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'rankingsControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$rankingsControllerHash();

  @$internal
  @override
  RankingsController create() => RankingsController();
}

String _$rankingsControllerHash() =>
    r'aa292b6374d2e503a6ccd413e4195be85d5b0b7b';

abstract class _$RankingsController extends $AsyncNotifier<RankingsState> {
  FutureOr<RankingsState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<RankingsState>, RankingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<RankingsState>, RankingsState>,
              AsyncValue<RankingsState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
