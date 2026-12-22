// lib/data/play/now_playing_channel.dart
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'now_playing_channel.g.dart';

/// Remote media command actions dispatched by macOS `MPRemoteCommandCenter`
/// (hardware media keys F7/F8/F9, Control Center Now Playing, AirPods/headset
/// controls, Touch Bar scrubbing).
enum NowPlayingRemoteActionType {
  play,
  pause,
  togglePlayPause,
  nextTrack,
  previousTrack,
  seek,
}

/// Remote command event emitted over `EventChannel('animeko/now_playing_events')`.
@immutable
class NowPlayingRemoteEvent {
  const NowPlayingRemoteEvent({required this.type, this.positionMs});

  final NowPlayingRemoteActionType type;
  final int? positionMs;

  factory NowPlayingRemoteEvent.fromMap(Map<Object?, Object?> map) {
    final rawType = map['type'];
    if (rawType is! String) {
      throw FormatException(
        'NowPlayingRemoteEvent map missing string "type" field: $map',
      );
    }
    return switch (rawType) {
      'play' => const NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.play,
      ),
      'pause' => const NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.pause,
      ),
      'togglePlayPause' => const NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.togglePlayPause,
      ),
      'nextTrack' => const NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.nextTrack,
      ),
      'previousTrack' => const NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.previousTrack,
      ),
      'seek' => NowPlayingRemoteEvent(
        type: NowPlayingRemoteActionType.seek,
        positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      ),
      _ => throw FormatException(
        'Unknown NowPlayingRemoteEvent type "$rawType": $map',
      ),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NowPlayingRemoteEvent &&
          other.type == type &&
          other.positionMs == positionMs;

  @override
  int get hashCode => Object.hash(type, positionMs);

  @override
  String toString() =>
      'NowPlayingRemoteEvent(type: $type, positionMs: $positionMs)';
}

/// Playback metadata pushed from Dart to `MPNowPlayingInfoCenter` via
/// `MethodChannel('animeko/now_playing')`.
@immutable
class NowPlayingMetadata {
  const NowPlayingMetadata({
    required this.title,
    this.artist,
    required this.durationMs,
    required this.positionMs,
    required this.isPlaying,
    this.rate = 1.0,
    this.canNext = false,
    this.canPrevious = false,
  });

  final String title;
  final String? artist;
  final int durationMs;
  final int positionMs;
  final bool isPlaying;
  final double rate;
  final bool canNext;
  final bool canPrevious;

  Map<String, Object?> toMap() => {
    'title': title,
    'artist': artist,
    'durationMs': durationMs,
    'positionMs': positionMs,
    'isPlaying': isPlaying,
    'rate': rate,
    'canNext': canNext,
    'canPrevious': canPrevious,
  };

  NowPlayingMetadata copyWith({
    String? title,
    String? artist,
    bool clearArtist = false,
    int? durationMs,
    int? positionMs,
    bool? isPlaying,
    double? rate,
    bool? canNext,
    bool? canPrevious,
  }) {
    return NowPlayingMetadata(
      title: title ?? this.title,
      artist: clearArtist ? null : (artist ?? this.artist),
      durationMs: durationMs ?? this.durationMs,
      positionMs: positionMs ?? this.positionMs,
      isPlaying: isPlaying ?? this.isPlaying,
      rate: rate ?? this.rate,
      canNext: canNext ?? this.canNext,
      canPrevious: canPrevious ?? this.canPrevious,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NowPlayingMetadata &&
          other.title == title &&
          other.artist == artist &&
          other.durationMs == durationMs &&
          other.positionMs == positionMs &&
          other.isPlaying == isPlaying &&
          other.rate == rate &&
          other.canNext == canNext &&
          other.canPrevious == canPrevious;

  @override
  int get hashCode => Object.hash(
    title,
    artist,
    durationMs,
    positionMs,
    isPlaying,
    rate,
    canNext,
    canPrevious,
  );
}

/// Dart bridge to macOS `NowPlayingBridge` (`macos/Runner/NowPlayingBridge.swift`),
/// publishing playback metadata to `MPNowPlayingInfoCenter` and streaming
/// remote media key actions from `MPRemoteCommandCenter`.
class NowPlayingChannel {
  NowPlayingChannel({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    bool? isSupported,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel('animeko/now_playing'),
       _eventChannel =
           eventChannel ?? const EventChannel('animeko/now_playing_events'),
       isSupported = isSupported ?? Platform.isMacOS;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final bool isSupported;

  StreamController<NowPlayingRemoteEvent>? _controller;

  /// Broadcast stream of remote media actions from macOS Now Playing / media keys.
  ///
  /// Gracefully closes as an empty stream without reporting a `FlutterError`
  /// when running on unsupported platforms or in default widget tests where no
  /// native stream handler is registered.
  Stream<NowPlayingRemoteEvent> get events {
    if (!isSupported) {
      return const Stream<NowPlayingRemoteEvent>.empty();
    }
    final existing = _controller;
    if (existing != null && !existing.isClosed) {
      return existing.stream;
    }

    final messenger = _eventChannel.binaryMessenger;
    final codec = _eventChannel.codec;
    final channelName = _eventChannel.name;
    final controlChannel = MethodChannel(channelName, codec, messenger);

    var listenerActive = false;
    late final StreamController<NowPlayingRemoteEvent> controller;
    controller = StreamController<NowPlayingRemoteEvent>.broadcast(
      onListen: () async {
        messenger.setMessageHandler(channelName, (ByteData? reply) async {
          if (reply == null) {
            if (identical(_controller, controller)) {
              _controller = null;
            }
            await controller.close();
            return null;
          }
          try {
            final Object? decoded = codec.decodeEnvelope(reply);
            if (decoded is Map) {
              controller.add(
                NowPlayingRemoteEvent.fromMap(
                  Map<Object?, Object?>.from(decoded),
                ),
              );
            }
          } on PlatformException catch (e, st) {
            controller.addError(e, st);
          } on FormatException catch (e, st) {
            controller.addError(e, st);
          }
          return null;
        });

        try {
          await controlChannel.invokeMethod<void>('listen');
          listenerActive = true;
        } on MissingPluginException {
          messenger.setMessageHandler(channelName, null);
          if (identical(_controller, controller)) {
            _controller = null;
          }
          await controller.close();
        } catch (e, st) {
          messenger.setMessageHandler(channelName, null);
          controller.addError(e, st);
        }
      },
      onCancel: () {
        messenger.setMessageHandler(channelName, null);
        if (!listenerActive) return;
        listenerActive = false;
        unawaited(
          controlChannel
              .invokeMethod<void>('cancel')
              .catchError(
                (_) {},
                test: (Object error) => error is MissingPluginException,
              ),
        );
      },
    );
    _controller = controller;
    return controller.stream;
  }

  /// Publishes current episode metadata, playback position/rate, and next/prev
  /// availability to macOS `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`.
  Future<void> updateMetadata(NowPlayingMetadata metadata) async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>(
        'updateMetadata',
        metadata.toMap(),
      );
    } on MissingPluginException {
      // Gracefully no-op in widget tests or non-macOS environments.
    }
  }

  /// Clears `MPNowPlayingInfoCenter` and disables registered remote command
  /// targets so media keys do not hijack other apps after leaving `PlayerScreen`.
  Future<void> clear() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Gracefully no-op in widget tests or non-macOS environments.
    }
  }
}

@Riverpod(keepAlive: true)
NowPlayingChannel nowPlayingChannel(Ref ref) => NowPlayingChannel();
