// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'source_override_storage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(sourceOverrideStorage)
final sourceOverrideStorageProvider = SourceOverrideStorageProvider._();

final class SourceOverrideStorageProvider
    extends
        $FunctionalProvider<
          AsyncValue<SourceOverrideStorage>,
          SourceOverrideStorage,
          FutureOr<SourceOverrideStorage>
        >
    with
        $FutureModifier<SourceOverrideStorage>,
        $FutureProvider<SourceOverrideStorage> {
  SourceOverrideStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: _noRetry,
        name: r'sourceOverrideStorageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sourceOverrideStorageHash();

  @$internal
  @override
  $FutureProviderElement<SourceOverrideStorage> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<SourceOverrideStorage> create(Ref ref) {
    return sourceOverrideStorage(ref);
  }
}

String _$sourceOverrideStorageHash() =>
    r'b9223410bde2878ccffd8a5924fc93d6249a9be4';

/// Synchronous revision counter per [subjectId] so widgets watching
/// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
/// mutate without re-creating the underlying storage instance.

@ProviderFor(SourceOverrideVersion)
final sourceOverrideVersionProvider = SourceOverrideVersionFamily._();

/// Synchronous revision counter per [subjectId] so widgets watching
/// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
/// mutate without re-creating the underlying storage instance.
final class SourceOverrideVersionProvider
    extends $NotifierProvider<SourceOverrideVersion, int> {
  /// Synchronous revision counter per [subjectId] so widgets watching
  /// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
  /// mutate without re-creating the underlying storage instance.
  SourceOverrideVersionProvider._({
    required SourceOverrideVersionFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'sourceOverrideVersionProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$sourceOverrideVersionHash();

  @override
  String toString() {
    return r'sourceOverrideVersionProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  SourceOverrideVersion create() => SourceOverrideVersion();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SourceOverrideVersionProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$sourceOverrideVersionHash() =>
    r'819136cbcff11533cc0313f5bb55fb521d59568a';

/// Synchronous revision counter per [subjectId] so widgets watching
/// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
/// mutate without re-creating the underlying storage instance.

final class SourceOverrideVersionFamily extends $Family
    with $ClassFamilyOverride<SourceOverrideVersion, int, int, int, int> {
  SourceOverrideVersionFamily._()
    : super(
        retry: null,
        name: r'sourceOverrideVersionProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Synchronous revision counter per [subjectId] so widgets watching
  /// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
  /// mutate without re-creating the underlying storage instance.

  SourceOverrideVersionProvider call(int subjectId) =>
      SourceOverrideVersionProvider._(argument: subjectId, from: this);

  @override
  String toString() => r'sourceOverrideVersionProvider';
}

/// Synchronous revision counter per [subjectId] so widgets watching
/// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
/// mutate without re-creating the underlying storage instance.

abstract class _$SourceOverrideVersion extends $Notifier<int> {
  late final _$args = ref.$arg as int;
  int get subjectId => _$args;

  int build(int subjectId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
