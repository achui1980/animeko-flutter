// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'playback_preferences_storage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(playbackPreferencesStorage)
final playbackPreferencesStorageProvider =
    PlaybackPreferencesStorageProvider._();

final class PlaybackPreferencesStorageProvider
    extends
        $FunctionalProvider<
          AsyncValue<PlaybackPreferencesStorage>,
          PlaybackPreferencesStorage,
          FutureOr<PlaybackPreferencesStorage>
        >
    with
        $FutureModifier<PlaybackPreferencesStorage>,
        $FutureProvider<PlaybackPreferencesStorage> {
  PlaybackPreferencesStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'playbackPreferencesStorageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$playbackPreferencesStorageHash();

  @$internal
  @override
  $FutureProviderElement<PlaybackPreferencesStorage> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PlaybackPreferencesStorage> create(Ref ref) {
    return playbackPreferencesStorage(ref);
  }
}

String _$playbackPreferencesStorageHash() =>
    r'852f5e131d6fc7db9c5b655eaf7640e12af0d960';
