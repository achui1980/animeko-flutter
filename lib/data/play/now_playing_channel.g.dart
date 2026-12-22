// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'now_playing_channel.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(nowPlayingChannel)
final nowPlayingChannelProvider = NowPlayingChannelProvider._();

final class NowPlayingChannelProvider
    extends
        $FunctionalProvider<
          NowPlayingChannel,
          NowPlayingChannel,
          NowPlayingChannel
        >
    with $Provider<NowPlayingChannel> {
  NowPlayingChannelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nowPlayingChannelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nowPlayingChannelHash();

  @$internal
  @override
  $ProviderElement<NowPlayingChannel> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  NowPlayingChannel create(Ref ref) {
    return nowPlayingChannel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NowPlayingChannel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NowPlayingChannel>(value),
    );
  }
}

String _$nowPlayingChannelHash() => r'704200d692340130679ccb187c976e0c652c87fa';
