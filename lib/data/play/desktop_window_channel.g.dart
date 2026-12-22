// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'desktop_window_channel.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(desktopWindowChannel)
final desktopWindowChannelProvider = DesktopWindowChannelProvider._();

final class DesktopWindowChannelProvider
    extends
        $FunctionalProvider<
          DesktopWindowChannel,
          DesktopWindowChannel,
          DesktopWindowChannel
        >
    with $Provider<DesktopWindowChannel> {
  DesktopWindowChannelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'desktopWindowChannelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$desktopWindowChannelHash();

  @$internal
  @override
  $ProviderElement<DesktopWindowChannel> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DesktopWindowChannel create(Ref ref) {
    return desktopWindowChannel(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DesktopWindowChannel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DesktopWindowChannel>(value),
    );
  }
}

String _$desktopWindowChannelHash() =>
    r'b19487d8afc46eb6744d48b69f7a9db45e595902';
