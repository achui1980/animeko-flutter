import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'android_multicast_channel.g.dart';

/// Acquires and releases Android's `WifiManager.MulticastLock` during SSDP
/// discovery so OEM ROMs deliver UDP discovery responses.
///
/// Safe no-op on non-Android platforms and in headless tests.
class AndroidMulticastChannel {
  AndroidMulticastChannel({MethodChannel? channel, bool Function()? isAndroid})
    : _channel = channel ?? const MethodChannel('animeko/android_multicast'),
      _isAndroid = isAndroid ?? (() => Platform.isAndroid);

  final MethodChannel _channel;
  final bool Function() _isAndroid;

  Future<void> acquire() async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<void>('acquire');
    } on MissingPluginException {
      // Headless tests or non-Android embedders.
    } on PlatformException {
      // Best-effort if Wi-Fi service is unavailable.
    }
  }

  Future<void> release() async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<void>('release');
    } on MissingPluginException {
      // Headless tests or non-Android embedders.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }
}

@Riverpod(keepAlive: true)
AndroidMulticastChannel androidMulticastChannel(Ref ref) {
  return AndroidMulticastChannel();
}
