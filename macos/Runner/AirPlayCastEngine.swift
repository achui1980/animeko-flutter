// macos/Runner/AirPlayCastEngine.swift
import AVFoundation
import CoreAudio
import CoreMedia
import FlutterMacOS

/// Wraps a dedicated, cast-only `AVPlayer` and bridges its lifecycle to
/// Flutter over a `MethodChannel` (commands) and `EventChannel`
/// (lifecycle & progress events). This is a second playback engine, entirely
/// separate from the app's primary media_kit/libmpv player — libmpv has
/// no AirPlay support and mpv's own maintainers have explicitly rejected
/// adding it (see `docs/superpowers/specs/2026-10-02-airplay-casting-design.md`
/// §2), so AirPlay casting requires this standalone `AVPlayer`-based path.
final class AirPlayCastEngine: NSObject, FlutterStreamHandler {
  /// Exposed internally so `MainFlutterWindow` can bind `AVRoutePickerView.player`
  /// to the exact same `AVPlayer` instance whose `isExternalPlaybackActive` we
  /// observe.
  let player = AVPlayer()

  private let methodChannel: FlutterMethodChannel
  private var eventSink: FlutterEventSink?
  private var statusObservation: NSKeyValueObservation?
  private var externalPlaybackObservation: NSKeyValueObservation?
  private var timeControlObservation: NSKeyValueObservation?
  private var periodicTimeObserver: Any?

  private var preparedURL: URL?
  private var preparedHeaders: [String: String] = [:]
  private var isPreparedStagingOnly = false

  init(methodChannel: FlutterMethodChannel) {
    self.methodChannel = methodChannel
    super.init()
    player.allowsExternalPlayback = true
    player.automaticallyWaitsToMinimizeStalling = true

    externalPlaybackObservation = player.observe(\.isExternalPlaybackActive, options: [.new]) {
      [weak self] player, change in
      guard let self = self, let isActive = change.newValue else { return }
      if isActive {
        let deviceName = self.resolveActiveOutputDeviceName()
        DispatchQueue.main.async {
          self.eventSink?(["type": "activated", "deviceName": deviceName])
        }
      } else {
        let positionMs = Self.safeMilliseconds(from: player.currentTime())
        DispatchQueue.main.async {
          self.player.pause()
          self.player.isMuted = true
          self.isPreparedStagingOnly = (self.preparedURL != nil)
          self.eventSink?(["type": "deactivated", "lastPositionMs": positionMs])
        }
      }
    }

    timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) {
      [weak self] player, _ in
      guard let self = self else { return }
      DispatchQueue.main.async {
        guard self.player.isExternalPlaybackActive else { return }
        self.emitProgressSnapshot()
      }
    }

    let interval = CMTime(seconds: 0.5, preferredTimescale: 1000)
    periodicTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) {
      [weak self] _ in
      guard let self = self, self.player.isExternalPlaybackActive else { return }
      self.emitProgressSnapshot()
    }
  }

  deinit {
    if let periodicTimeObserver {
      player.removeTimeObserver(periodicTimeObserver)
    }
    statusObservation?.invalidate()
    externalPlaybackObservation?.invalidate()
    timeControlObservation?.invalidate()
  }

  func emitPickerState(isOpen: Bool) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(["type": isOpen ? "pickerOpened" : "pickerClosed"])
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "prepareCast":
      guard let args = call.arguments as? [String: Any],
        let urlString = args["url"] as? String,
        let url = URL(string: urlString)
      else {
        result(
          FlutterError(code: "bad_args", message: "prepareCast missing url", details: nil)
        )
        return
      }
      let headers = args["headers"] as? [String: String] ?? [:]
      prepareCast(url: url, headers: headers)
      result(nil)
    case "clearPreparedCast":
      clearPreparedCast()
      result(nil)
    case "stopCast":
      stopCast()
      result(nil)
    case "startCast":
      guard let args = call.arguments as? [String: Any],
        let urlString = args["url"] as? String,
        let url = URL(string: urlString),
        let positionMs = args["positionMs"] as? Int
      else {
        result(
          FlutterError(
            code: "bad_args",
            message: "startCast missing url/positionMs",
            details: nil
          )
        )
        return
      }
      let headers = args["headers"] as? [String: String] ?? [:]
      startCast(url: url, headers: headers, positionMs: positionMs)
      result(nil)
    case "play":
      player.isMuted = false
      player.play()
      emitProgressSnapshot()
      result(nil)
    case "pause":
      player.pause()
      emitProgressSnapshot()
      result(nil)
    case "seek":
      guard let args = call.arguments as? [String: Any],
        let positionMs = args["positionMs"] as? Int
      else {
        result(
          FlutterError(code: "bad_args", message: "seek missing positionMs", details: nil)
        )
        return
      }
      let target = CMTime(seconds: Double(max(0, positionMs)) / 1000, preferredTimescale: 1000)
      player.seek(to: target) { [weak self] _ in
        DispatchQueue.main.async {
          self?.emitProgressSnapshot()
        }
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Pre-loads a paused, muted `AVPlayerItem` so `AVPlayer` instantiates its
  /// underlying `FigPlayer` before the user opens `AVRoutePickerView`. Without
  /// a `currentItem`, `-[AVPlayer setOutputContext:]` cannot attach to AirPlay
  /// and `isExternalPlaybackActive` never flips to `true`.
  private func prepareCast(url: URL, headers: [String: String]) {
    guard !player.isExternalPlaybackActive else { return }
    if preparedURL == url && preparedHeaders == headers && player.currentItem != nil {
      return
    }
    preparedURL = url
    preparedHeaders = headers
    isPreparedStagingOnly = true

    let item = makePlayerItem(url: url, headers: headers, stagingOnly: true)
    observeItemStatus(item, emitFailureWhileStaging: false)
    player.isMuted = true
    player.pause()
    player.replaceCurrentItem(with: item)
  }

  private func clearPreparedCast() {
    guard !player.isExternalPlaybackActive else { return }
    statusObservation?.invalidate()
    statusObservation = nil
    preparedURL = nil
    preparedHeaders = [:]
    isPreparedStagingOnly = false
    player.pause()
    player.replaceCurrentItem(with: nil)
  }

  private func stopCast() {
    statusObservation?.invalidate()
    statusObservation = nil
    preparedURL = nil
    preparedHeaders = [:]
    isPreparedStagingOnly = false
    player.pause()
    player.isMuted = true
    player.replaceCurrentItem(with: nil)
    if player.isExternalPlaybackActive {
      player.allowsExternalPlayback = false
      player.allowsExternalPlayback = true
    }
  }

  private func startCast(url: URL, headers: [String: String], positionMs: Int) {
    isPreparedStagingOnly = false
    let canReusePreparedItem =
      preparedURL == url &&
      preparedHeaders == headers &&
      player.currentItem != nil &&
      player.currentItem?.status != .failed

    let item: AVPlayerItem
    if canReusePreparedItem, let existing = player.currentItem {
      item = existing
      item.preferredForwardBufferDuration = 0
      observeItemStatus(item, emitFailureWhileStaging: true)
    } else {
      preparedURL = url
      preparedHeaders = headers
      item = makePlayerItem(url: url, headers: headers, stagingOnly: false)
      observeItemStatus(item, emitFailureWhileStaging: true)
      player.replaceCurrentItem(with: item)
    }

    player.isMuted = false
    let target = CMTime(seconds: Double(max(0, positionMs)) / 1000, preferredTimescale: 1000)
    player.seek(to: target) { [weak self] _ in
      guard let self = self else { return }
      DispatchQueue.main.async {
        self.player.isMuted = false
        self.player.play()
        self.emitProgressSnapshot()
      }
    }
  }

  private func makePlayerItem(
    url: URL,
    headers: [String: String],
    stagingOnly: Bool
  ) -> AVPlayerItem {
    let options: [String: Any] = headers.isEmpty
      ? [:]
      : ["AVURLAssetHTTPHeaderFieldsKey": headers]
    let asset = AVURLAsset(url: url, options: options)
    let item = AVPlayerItem(asset: asset)
    if stagingOnly {
      item.preferredForwardBufferDuration = 1.0
    }
    return item
  }

  private func observeItemStatus(_ item: AVPlayerItem, emitFailureWhileStaging: Bool) {
    statusObservation?.invalidate()
    statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      guard let self = self else { return }
      if item.status == .readyToPlay {
        DispatchQueue.main.async {
          if self.player.isExternalPlaybackActive {
            self.emitProgressSnapshot()
          }
        }
        return
      }
      guard item.status == .failed else { return }
      let reason = item.error?.localizedDescription ?? "未知错误"
      DispatchQueue.main.async {
        guard emitFailureWhileStaging || self.player.isExternalPlaybackActive else { return }
        self.eventSink?(["type": "failed", "reason": reason])
      }
    }
  }

  private func emitProgressSnapshot() {
    guard let sink = eventSink else { return }
    let positionMs = Self.safeMilliseconds(from: player.currentTime())
    let durationMs = Self.safeMilliseconds(from: player.currentItem?.duration ?? .zero)
    let isPlaying = player.timeControlStatus != .paused || player.rate > 0
    sink([
      "type": "progress",
      "positionMs": positionMs,
      "durationMs": durationMs,
      "isPlaying": isPlaying,
    ])
  }

  private static func safeMilliseconds(from time: CMTime) -> Int {
    let seconds = CMTimeGetSeconds(time)
    guard seconds.isFinite && seconds > 0 else { return 0 }
    return Int((seconds * 1000.0).rounded())
  }

  private func resolveActiveOutputDeviceName() -> String {
    var deviceId = AudioDeviceID(0)
    var deviceIdSize = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &deviceIdSize, &deviceId
    )
    guard status == noErr else { return "AirPlay 设备" }

    var name: Unmanaged<CFString>?
    var nameSize = UInt32(MemoryLayout<CFString?>.size)
    var nameAddress = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    status = withUnsafeMutablePointer(to: &name) { ptr in
      AudioObjectGetPropertyData(deviceId, &nameAddress, 0, nil, &nameSize, ptr)
    }
    guard status == noErr, let cfName = name?.takeRetainedValue() else { return "AirPlay 设备" }
    return cfName as String
  }

  // MARK: FlutterStreamHandler (EventChannel)

  func onListen(withArguments arguments: Any?, eventSink: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = eventSink
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }
}
