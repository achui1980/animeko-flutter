// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'watch_history_storage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(watchHistoryStorage)
final watchHistoryStorageProvider = WatchHistoryStorageProvider._();

final class WatchHistoryStorageProvider
    extends
        $FunctionalProvider<
          AsyncValue<WatchHistoryStorage>,
          WatchHistoryStorage,
          FutureOr<WatchHistoryStorage>
        >
    with
        $FutureModifier<WatchHistoryStorage>,
        $FutureProvider<WatchHistoryStorage> {
  WatchHistoryStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'watchHistoryStorageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$watchHistoryStorageHash();

  @$internal
  @override
  $FutureProviderElement<WatchHistoryStorage> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<WatchHistoryStorage> create(Ref ref) {
    return watchHistoryStorage(ref);
  }
}

String _$watchHistoryStorageHash() =>
    r'35859a3869e607ae1a7c9c0fc2dce42aa3750a68';
