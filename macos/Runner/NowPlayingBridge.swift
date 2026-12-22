import Cocoa
import FlutterMacOS
import MediaPlayer

/// Bridges macOS `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` to Dart
/// so hardware media keys (F7/F8/F9), Control Center Now Playing, AirPods, and
/// TouchBar work globally while `PlayerScreen` is active, and release cleanly
/// on exit.
final class NowPlayingBridge: NSObject, FlutterStreamHandler {
  static let methodChannelName = "animeko/now_playing"
  static let eventChannelName = "animeko/now_playing_events"

  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?

  private var playTarget: Any?
  private var pauseTarget: Any?
  private var togglePlayPauseTarget: Any?
  private var nextTrackTarget: Any?
  private var previousTrackTarget: Any?
  private var changePositionTarget: Any?
  private var isDisposed = false

  init(messenger: FlutterBinaryMessenger) {
    self.methodChannel = FlutterMethodChannel(
      name: Self.methodChannelName,
      binaryMessenger: messenger
    )
    self.eventChannel = FlutterEventChannel(
      name: Self.eventChannelName,
      binaryMessenger: messenger
    )
    super.init()

    registerRemoteCommandTargets()

    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    eventChannel.setStreamHandler(self)
  }

  deinit {
    dispose()
  }

  func dispose() {
    guard !isDisposed else { return }
    isDisposed = true

    methodChannel.setMethodCallHandler(nil)
    eventChannel.setStreamHandler(nil)
    eventSink = nil

    clearNowPlayingState()
    unregisterRemoteCommandTargets()
  }

  // MARK: - FlutterStreamHandler

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  // MARK: - MethodChannel

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "updateMetadata":
      guard let args = call.arguments as? [String: Any],
        let title = args["title"] as? String
      else {
        result(
          FlutterError(
            code: "bad_args",
            message: "updateMetadata requires title",
            details: nil
          )
        )
        return
      }
      let artist = args["artist"] as? String
      let durationMs = (args["durationMs"] as? NSNumber)?.intValue ?? 0
      let positionMs = (args["positionMs"] as? NSNumber)?.intValue ?? 0
      let isPlaying = (args["isPlaying"] as? Bool) ?? false
      let rate = (args["rate"] as? NSNumber)?.doubleValue ?? 1.0
      let canNext = (args["canNext"] as? Bool) ?? false
      let canPrevious = (args["canPrevious"] as? Bool) ?? false

      updateMetadata(
        title: title,
        artist: artist,
        durationMs: durationMs,
        positionMs: positionMs,
        isPlaying: isPlaying,
        rate: rate,
        canNext: canNext,
        canPrevious: canPrevious
      )
      result(nil)

    case "clear":
      clearNowPlayingState()
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func updateMetadata(
    title: String,
    artist: String?,
    durationMs: Int,
    positionMs: Int,
    isPlaying: Bool,
    rate: Double,
    canNext: Bool,
    canPrevious: Bool
  ) {
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyPlaybackDuration: Double(max(0, durationMs)) / 1000.0,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(max(0, positionMs)) / 1000.0,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
    ]
    if let artist = artist, !artist.isEmpty {
      info[MPMediaItemPropertyArtist] = artist
    }

    let infoCenter = MPNowPlayingInfoCenter.default()
    infoCenter.nowPlayingInfo = info
    infoCenter.playbackState = isPlaying ? .playing : .paused

    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.isEnabled = true
    commandCenter.pauseCommand.isEnabled = true
    commandCenter.togglePlayPauseCommand.isEnabled = true
    commandCenter.changePlaybackPositionCommand.isEnabled = true
    commandCenter.nextTrackCommand.isEnabled = canNext
    commandCenter.previousTrackCommand.isEnabled = canPrevious
  }

  private func clearNowPlayingState() {
    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.isEnabled = false
    commandCenter.pauseCommand.isEnabled = false
    commandCenter.togglePlayPauseCommand.isEnabled = false
    commandCenter.nextTrackCommand.isEnabled = false
    commandCenter.previousTrackCommand.isEnabled = false
    commandCenter.changePlaybackPositionCommand.isEnabled = false

    let infoCenter = MPNowPlayingInfoCenter.default()
    infoCenter.nowPlayingInfo = nil
    infoCenter.playbackState = .stopped
  }

  // MARK: - MPRemoteCommandCenter

  private func registerRemoteCommandTargets() {
    let commandCenter = MPRemoteCommandCenter.shared()

    commandCenter.playCommand.isEnabled = false
    playTarget = commandCenter.playCommand.addTarget { [weak self] _ in
      self?.emitRemoteEvent(["type": "play"])
      return .success
    }

    commandCenter.pauseCommand.isEnabled = false
    pauseTarget = commandCenter.pauseCommand.addTarget { [weak self] _ in
      self?.emitRemoteEvent(["type": "pause"])
      return .success
    }

    commandCenter.togglePlayPauseCommand.isEnabled = false
    togglePlayPauseTarget = commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.emitRemoteEvent(["type": "togglePlayPause"])
      return .success
    }

    commandCenter.nextTrackCommand.isEnabled = false
    nextTrackTarget = commandCenter.nextTrackCommand.addTarget { [weak self] _ in
      self?.emitRemoteEvent(["type": "nextTrack"])
      return .success
    }

    commandCenter.previousTrackCommand.isEnabled = false
    previousTrackTarget = commandCenter.previousTrackCommand.addTarget { [weak self] _ in
      self?.emitRemoteEvent(["type": "previousTrack"])
      return .success
    }

    commandCenter.changePlaybackPositionCommand.isEnabled = false
    changePositionTarget = commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      let positionMs = Int(posEvent.positionTime * 1000)
      self?.emitRemoteEvent(["type": "seek", "positionMs": positionMs])
      return .success
    }
  }

  private func unregisterRemoteCommandTargets() {
    let commandCenter = MPRemoteCommandCenter.shared()
    if let token = playTarget {
      commandCenter.playCommand.removeTarget(token)
      playTarget = nil
    }
    if let token = pauseTarget {
      commandCenter.pauseCommand.removeTarget(token)
      pauseTarget = nil
    }
    if let token = togglePlayPauseTarget {
      commandCenter.togglePlayPauseCommand.removeTarget(token)
      togglePlayPauseTarget = nil
    }
    if let token = nextTrackTarget {
      commandCenter.nextTrackCommand.removeTarget(token)
      nextTrackTarget = nil
    }
    if let token = previousTrackTarget {
      commandCenter.previousTrackCommand.removeTarget(token)
      previousTrackTarget = nil
    }
    if let token = changePositionTarget {
      commandCenter.changePlaybackPositionCommand.removeTarget(token)
      changePositionTarget = nil
    }
  }

  private func emitRemoteEvent(_ payload: [String: Any]) {
    if Thread.isMainThread {
      eventSink?(payload)
    } else {
      DispatchQueue.main.async { [weak self] in
        self?.eventSink?(payload)
      }
    }
  }
}
