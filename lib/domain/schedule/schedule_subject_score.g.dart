// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_subject_score.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(scheduleScoreCache)
final scheduleScoreCacheProvider = ScheduleScoreCacheProvider._();

final class ScheduleScoreCacheProvider
    extends
        $FunctionalProvider<
          ScheduleScoreCache,
          ScheduleScoreCache,
          ScheduleScoreCache
        >
    with $Provider<ScheduleScoreCache> {
  ScheduleScoreCacheProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleScoreCacheProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleScoreCacheHash();

  @$internal
  @override
  $ProviderElement<ScheduleScoreCache> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ScheduleScoreCache create(Ref ref) {
    return scheduleScoreCache(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ScheduleScoreCache value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ScheduleScoreCache>(value),
    );
  }
}

String _$scheduleScoreCacheHash() =>
    r'ba1eef019e23bcbde782241c6b7f956651e389d3';

@ProviderFor(scheduleSubjectScore)
final scheduleSubjectScoreProvider = ScheduleSubjectScoreFamily._();

final class ScheduleSubjectScoreProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  ScheduleSubjectScoreProvider._({
    required ScheduleSubjectScoreFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'scheduleSubjectScoreProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$scheduleSubjectScoreHash();

  @override
  String toString() {
    return r'scheduleSubjectScoreProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as int;
    return scheduleSubjectScore(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ScheduleSubjectScoreProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$scheduleSubjectScoreHash() =>
    r'1f15a64d9f6c71e1eb2ab9d37583e9e926f85fa8';

final class ScheduleSubjectScoreFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, int> {
  ScheduleSubjectScoreFamily._()
    : super(
        retry: null,
        name: r'scheduleSubjectScoreProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  ScheduleSubjectScoreProvider call(int subjectId) =>
      ScheduleSubjectScoreProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'scheduleSubjectScoreProvider';
}
