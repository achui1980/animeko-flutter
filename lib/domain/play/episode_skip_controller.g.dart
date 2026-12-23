// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'episode_skip_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(EpisodeSkipController)
final episodeSkipControllerProvider = EpisodeSkipControllerFamily._();

final class EpisodeSkipControllerProvider
    extends $NotifierProvider<EpisodeSkipController, EpisodeSkipPlan> {
  EpisodeSkipControllerProvider._({
    required EpisodeSkipControllerFamily super.from,
    required ({int subjectId, String? episodeNumber}) super.argument,
  }) : super(
         retry: null,
         name: r'episodeSkipControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$episodeSkipControllerHash();

  @override
  String toString() {
    return r'episodeSkipControllerProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  EpisodeSkipController create() => EpisodeSkipController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EpisodeSkipPlan value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EpisodeSkipPlan>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EpisodeSkipControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$episodeSkipControllerHash() =>
    r'1a7b35707d3ab1f3978911f8f21641bb53bf1db5';

final class EpisodeSkipControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          EpisodeSkipController,
          EpisodeSkipPlan,
          EpisodeSkipPlan,
          EpisodeSkipPlan,
          ({int subjectId, String? episodeNumber})
        > {
  EpisodeSkipControllerFamily._()
    : super(
        retry: null,
        name: r'episodeSkipControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  EpisodeSkipControllerProvider call({
    required int subjectId,
    String? episodeNumber,
  }) => EpisodeSkipControllerProvider._(
    argument: (subjectId: subjectId, episodeNumber: episodeNumber),
    from: this,
  );

  @override
  String toString() => r'episodeSkipControllerProvider';
}

abstract class _$EpisodeSkipController extends $Notifier<EpisodeSkipPlan> {
  late final _$args = ref.$arg as ({int subjectId, String? episodeNumber});
  int get subjectId => _$args.subjectId;
  String? get episodeNumber => _$args.episodeNumber;

  EpisodeSkipPlan build({required int subjectId, String? episodeNumber});
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<EpisodeSkipPlan, EpisodeSkipPlan>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EpisodeSkipPlan, EpisodeSkipPlan>,
              EpisodeSkipPlan,
              Object?,
              Object?
            >;
    element.handleCreate(
      ref,
      () => build(
        subjectId: _$args.subjectId,
        episodeNumber: _$args.episodeNumber,
      ),
    );
  }
}
