// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'android_multicast_channel.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(androidMulticastChannel)
final androidMulticastChannelProvider = AndroidMulticastChannelProvider._();

final class AndroidMulticastChannelProvider
    extends
        $FunctionalProvider<
          AndroidMulticastChannel,
          AndroidMulticastChannel,
          AndroidMulticastChannel
        >
    with $Provider<AndroidMulticastChannel> {
  AndroidMulticastChannelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'androidMulticastChannelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$androidMulticastChannelHash();

  @$internal
  @override
  $ProviderElement<AndroidMulticastChannel> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AndroidMulticastChannel create(Ref ref) {
    return androidMulticastChannel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AndroidMulticastChannel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AndroidMulticastChannel>(value),
    );
  }
}

String _$androidMulticastChannelHash() =>
    r'9ee526df0a2749126381ccc0c1677d9183242690';
