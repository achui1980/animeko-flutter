// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'continue_watching_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Resolves the target and its label together from the same progress snapshot.

@ProviderFor(_continueWatchingResolution)
final _continueWatchingResolutionProvider =
    _ContinueWatchingResolutionFamily._();

/// Resolves the target and its label together from the same progress snapshot.

final class _ContinueWatchingResolutionProvider
    extends
        $FunctionalProvider<
          AsyncValue<({SubjectEpisode? episode, bool resumed})>,
          ({SubjectEpisode? episode, bool resumed}),
          FutureOr<({SubjectEpisode? episode, bool resumed})>
        >
    with
        $FutureModifier<({SubjectEpisode? episode, bool resumed})>,
        $FutureProvider<({SubjectEpisode? episode, bool resumed})> {
  /// Resolves the target and its label together from the same progress snapshot.
  _ContinueWatchingResolutionProvider._({
    required _ContinueWatchingResolutionFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'_continueWatchingResolutionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$_continueWatchingResolutionHash();

  @override
  String toString() {
    return r'_continueWatchingResolutionProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<({SubjectEpisode? episode, bool resumed})>
  $createElement($ProviderPointer pointer) => $FutureProviderElement(pointer);

  @override
  FutureOr<({SubjectEpisode? episode, bool resumed})> create(Ref ref) {
    final argument = this.argument as int;
    return _continueWatchingResolution(ref, subjectId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is _ContinueWatchingResolutionProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$_continueWatchingResolutionHash() =>
    r'4c49dc054bd99640a5036470718a691024a16bf1';

/// Resolves the target and its label together from the same progress snapshot.

final class _ContinueWatchingResolutionFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<({SubjectEpisode? episode, bool resumed})>,
          int
        > {
  _ContinueWatchingResolutionFamily._()
    : super(
        retry: null,
        name: r'_continueWatchingResolutionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resolves the target and its label together from the same progress snapshot.

  _ContinueWatchingResolutionProvider call({required int subjectId}) =>
      _ContinueWatchingResolutionProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'_continueWatchingResolutionProvider';
}

/// The selected main episode, or null when the episode list is empty.
/// Episode-list errors propagate; storage and progress failures degrade safely.

@ProviderFor(continueWatching)
final continueWatchingProvider = ContinueWatchingFamily._();

/// The selected main episode, or null when the episode list is empty.
/// Episode-list errors propagate; storage and progress failures degrade safely.

final class ContinueWatchingProvider
    extends
        $FunctionalProvider<
          AsyncValue<SubjectEpisode?>,
          SubjectEpisode?,
          FutureOr<SubjectEpisode?>
        >
    with $FutureModifier<SubjectEpisode?>, $FutureProvider<SubjectEpisode?> {
  /// The selected main episode, or null when the episode list is empty.
  /// Episode-list errors propagate; storage and progress failures degrade safely.
  ContinueWatchingProvider._({
    required ContinueWatchingFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'continueWatchingProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$continueWatchingHash();

  @override
  String toString() {
    return r'continueWatchingProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<SubjectEpisode?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<SubjectEpisode?> create(Ref ref) {
    final argument = this.argument as int;
    return continueWatching(ref, subjectId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ContinueWatchingProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$continueWatchingHash() => r'75370e48c0ade57b0e721cb7cc6a1be5e1f2ca48';

/// The selected main episode, or null when the episode list is empty.
/// Episode-list errors propagate; storage and progress failures degrade safely.

final class ContinueWatchingFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<SubjectEpisode?>, int> {
  ContinueWatchingFamily._()
    : super(
        retry: null,
        name: r'continueWatchingProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The selected main episode, or null when the episode list is empty.
  /// Episode-list errors propagate; storage and progress failures degrade safely.

  ContinueWatchingProvider call({required int subjectId}) =>
      ContinueWatchingProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'continueWatchingProvider';
}

/// Whether selection is based on a valid local record or watched progress.

@ProviderFor(isContinueWatchingResumed)
final isContinueWatchingResumedProvider = IsContinueWatchingResumedFamily._();

/// Whether selection is based on a valid local record or watched progress.

final class IsContinueWatchingResumedProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether selection is based on a valid local record or watched progress.
  IsContinueWatchingResumedProvider._({
    required IsContinueWatchingResumedFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'isContinueWatchingResumedProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$isContinueWatchingResumedHash();

  @override
  String toString() {
    return r'isContinueWatchingResumedProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    final argument = this.argument as int;
    return isContinueWatchingResumed(ref, subjectId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is IsContinueWatchingResumedProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$isContinueWatchingResumedHash() =>
    r'a2b688e2c2fb1b1e8bb7b563ea2c4fb8b3e0416c';

/// Whether selection is based on a valid local record or watched progress.

final class IsContinueWatchingResumedFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<bool>, int> {
  IsContinueWatchingResumedFamily._()
    : super(
        retry: null,
        name: r'isContinueWatchingResumedProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Whether selection is based on a valid local record or watched progress.

  IsContinueWatchingResumedProvider call({required int subjectId}) =>
      IsContinueWatchingResumedProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'isContinueWatchingResumedProvider';
}
