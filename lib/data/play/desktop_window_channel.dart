// lib/data/play/desktop_window_channel.dart
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'desktop_window_channel.g.dart';

/// Thin Dart wrapper around the native macOS `DesktopWindowBridge`
/// (`macos/Runner/DesktopWindowBridge.swift`), controlling the global floating
/// mini-player (`NSWindow.Level.floating`, 16:9 aspect-locked borderless PiP)
/// via `MethodChannel('animeko/desktop_window')`.
class DesktopWindowChannel {
  DesktopWindowChannel({MethodChannel? methodChannel, bool? isSupported})
    : _methodChannel =
          methodChannel ?? const MethodChannel('animeko/desktop_window'),
      isSupported = isSupported ?? Platform.isMacOS;

  final MethodChannel _methodChannel;

  /// Whether native floating mini-player window control is supported on the
  /// current platform (`true` on macOS by default; injectable for tests).
  final bool isSupported;

  /// Transitions the application window into a floating 16:9 mini-player
  /// anchored at the bottom-right of the active screen's visible frame.
  Future<void> enterMiniPlayer({
    double width = 420,
    double height = 236,
  }) async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('enterMiniPlayer', {
        'width': width,
        'height': height,
      });
    } on MissingPluginException {
      // Gracefully no-op in widget tests or non-macOS environments where the
      // native bridge is not registered.
    }
  }

  /// Restores the application window from floating mini-player mode back to
  /// its previously saved normal frame and chrome. Idempotent when not in mini
  /// mode.
  Future<void> exitMiniPlayer() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('exitMiniPlayer');
    } on MissingPluginException {
      // Gracefully no-op when native bridge is not registered.
    }
  }

  /// Initiates a native macOS window drag (`NSWindow.performDrag(with:)`) from
  /// the current mouse-down/pan gesture event.
  Future<void> startWindowDrag() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('startWindowDrag');
    } on MissingPluginException {
      // Gracefully no-op when native bridge is not registered.
    }
  }

  /// Queries whether the native macOS window is currently in floating
  /// mini-player mode.
  Future<bool> isMiniPlayer() async {
    if (!isSupported) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>('isMiniPlayer');
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}

@Riverpod(keepAlive: true)
DesktopWindowChannel desktopWindowChannel(Ref ref) => DesktopWindowChannel();
