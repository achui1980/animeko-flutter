import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';

/// Pure-Dart [PlatformPlayer] fake for driving a real [Player] instance in
/// widget and unit tests without loading native libmpv.
class FakePlatformPlayer extends PlatformPlayer {
  FakePlatformPlayer({
    super.configuration = const PlayerConfiguration(),
    this.throwOnPropertyAccess = false,
  });

  bool throwOnPropertyAccess;
  bool disposed = false;
  Playable? lastOpened;
  final List<bool> openPlayFlags = <bool>[];
  Uint8List? screenshotBytes;
  final Map<String, String> properties = <String, String>{};
  final List<Duration> seeks = <Duration>[];

  bool get hasErrorListener => errorController.hasListener;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    lastOpened = playable;
    openPlayFlags.add(play);
    state = state.copyWith(playing: play, completed: false);
    playingController.add(play);
    completedController.add(false);
  }

  @override
  Future<void> stop() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> play() async {
    state = state.copyWith(playing: true);
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    playingController.add(false);
  }

  @override
  Future<void> playOrPause() async {
    if (state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    state = state.copyWith(position: duration);
    positionController.add(duration);
  }

  @override
  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume);
    volumeController.add(volume);
  }

  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    final nextTrack = state.track.copyWith(subtitle: track);
    state = state.copyWith(track: nextTrack);
    trackController.add(nextTrack);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    final nextTrack = state.track.copyWith(audio: track);
    state = state.copyWith(track: nextTrack);
    trackController.add(nextTrack);
  }

  @override
  Future<Uint8List?> screenshot({
    String? format = 'image/jpeg',
    bool includeLibassSubtitles = false,
  }) async {
    return screenshotBytes;
  }

  Future<void> setProperty(String property, String value) async {
    if (throwOnPropertyAccess) {
      throw UnsupportedError('Not a NativePlayer');
    }
    properties[property] = value;
  }

  Future<String> getProperty(String property) async {
    if (throwOnPropertyAccess) {
      throw UnsupportedError('Not a NativePlayer');
    }
    return properties[property] ?? '';
  }

  void emitTracks(Tracks tracks, {Track? activeTrack}) {
    state = state.copyWith(tracks: tracks, track: activeTrack ?? state.track);
    tracksController.add(tracks);
    if (activeTrack != null) {
      trackController.add(activeTrack);
    }
  }

  void emitPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  void emitDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
  }

  void emitBuffering(bool buffering) {
    state = state.copyWith(buffering: buffering);
    bufferingController.add(buffering);
  }

  void emitCompleted(bool completed) {
    state = state.copyWith(completed: completed);
    completedController.add(completed);
  }

  void emitError(String message) {
    errorController.add(message);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}
