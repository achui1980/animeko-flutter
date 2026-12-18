// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'media_source_preferences_storage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(mediaSourcePreferencesStorage)
final mediaSourcePreferencesStorageProvider =
    MediaSourcePreferencesStorageProvider._();

final class MediaSourcePreferencesStorageProvider
    extends
        $FunctionalProvider<
          AsyncValue<MediaSourcePreferencesStorage>,
          MediaSourcePreferencesStorage,
          FutureOr<MediaSourcePreferencesStorage>
        >
    with
        $FutureModifier<MediaSourcePreferencesStorage>,
        $FutureProvider<MediaSourcePreferencesStorage> {
  MediaSourcePreferencesStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mediaSourcePreferencesStorageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mediaSourcePreferencesStorageHash();

  @$internal
  @override
  $FutureProviderElement<MediaSourcePreferencesStorage> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<MediaSourcePreferencesStorage> create(Ref ref) {
    return mediaSourcePreferencesStorage(ref);
  }
}

String _$mediaSourcePreferencesStorageHash() =>
    r'67ecd4db8b0097196ab67ff396f996400865f1f0';

@ProviderFor(MediaSourcePreferencesController)
final mediaSourcePreferencesControllerProvider =
    MediaSourcePreferencesControllerProvider._();

final class MediaSourcePreferencesControllerProvider
    extends
        $AsyncNotifierProvider<
          MediaSourcePreferencesController,
          MediaSourcePreferences
        > {
  MediaSourcePreferencesControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mediaSourcePreferencesControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mediaSourcePreferencesControllerHash();

  @$internal
  @override
  MediaSourcePreferencesController create() =>
      MediaSourcePreferencesController();
}

String _$mediaSourcePreferencesControllerHash() =>
    r'25460e0ec09675fef67248e4c9f58aca5b4a9b8e';

abstract class _$MediaSourcePreferencesController
    extends $AsyncNotifier<MediaSourcePreferences> {
  FutureOr<MediaSourcePreferences> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<MediaSourcePreferences>, MediaSourcePreferences>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<MediaSourcePreferences>,
                MediaSourcePreferences
              >,
              AsyncValue<MediaSourcePreferences>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
