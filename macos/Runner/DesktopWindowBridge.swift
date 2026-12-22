import Cocoa
import FlutterMacOS

/// Native macOS window controller for the always-on-top 16:9 PiP mini-player.
///
/// Reuses the single `MainFlutterWindow` instance so `media_kit`'s OpenGL/Metal
/// texture stays attached without re-creating a second `FlutterEngine`.
final class DesktopWindowBridge: NSObject {
  static let channelName = "animeko/desktop_window"

  private static let defaultMiniWidth: Double = 420.0
  private static let defaultMiniHeight: Double = 236.0
  private static let miniMinSize = NSSize(width: 280, height: 158)
  private static let normalFallbackMinSize = NSSize(width: 900, height: 620)
  private static let screenMargin: CGFloat = 24.0

  private weak var window: NSWindow?
  private let methodChannel: FlutterMethodChannel

  private var miniPlayerActive = false
  private var savedFrame: NSRect?
  private var savedMinSize: NSSize?
  private var savedContentMinSize: NSSize?
  private var savedLevel: NSWindow.Level?
  private var savedCollectionBehavior: NSWindow.CollectionBehavior?
  private var savedTitleVisibility: NSWindow.TitleVisibility?
  private var savedTitlebarAppearsTransparent: Bool?
  private var savedIsMovableByWindowBackground: Bool?

  private var fullScreenExitObserver: NSObjectProtocol?
  private var fullScreenFallbackWorkItem: DispatchWorkItem?

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    self.methodChannel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    super.init()

    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    cancelPendingFullScreenTransition()
    methodChannel.setMethodCallHandler(nil)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "enterMiniPlayer":
      let args = call.arguments as? [String: Any]
      let width = (args?["width"] as? NSNumber)?.doubleValue ?? Self.defaultMiniWidth
      let height = (args?["height"] as? NSNumber)?.doubleValue ?? Self.defaultMiniHeight
      enterMiniPlayer(width: width, height: height) {
        result(nil)
      }
    case "exitMiniPlayer":
      exitMiniPlayer()
      result(nil)
    case "startWindowDrag":
      startWindowDrag()
      result(nil)
    case "isMiniPlayer":
      result(isMiniPlayer())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func enterMiniPlayer(
    width: Double = defaultMiniWidth,
    height: Double = defaultMiniHeight,
    completion: @escaping () -> Void
  ) {
    guard let window = self.window else {
      completion()
      return
    }

    cancelPendingFullScreenTransition()

    if window.styleMask.contains(.fullScreen) {
      var completed = false
      let finishTransition: () -> Void = { [weak self] in
        guard !completed else { return }
        completed = true
        guard let self = self else {
          completion()
          return
        }
        self.cancelPendingFullScreenTransition()
        if let activeWindow = self.window {
          self.applyMiniPlayer(on: activeWindow, width: width, height: height)
        }
        completion()
      }

      fullScreenExitObserver = NotificationCenter.default.addObserver(
        forName: NSWindow.didExitFullScreenNotification,
        object: window,
        queue: .main
      ) { _ in
        finishTransition()
      }

      let fallback = DispatchWorkItem {
        finishTransition()
      }
      fullScreenFallbackWorkItem = fallback
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: fallback)

      window.toggleFullScreen(nil)
      return
    }

    applyMiniPlayer(on: window, width: width, height: height)
    completion()
  }

  func exitMiniPlayer() {
    cancelPendingFullScreenTransition()
    guard miniPlayerActive else {
      return
    }
    miniPlayerActive = false

    guard let window = self.window else {
      clearSavedState()
      return
    }

    // Reset resizeIncrements to clear the 16:9 aspectRatio lock in AppKit.
    window.resizeIncrements = NSSize(width: 1.0, height: 1.0)
    window.contentResizeIncrements = NSSize(width: 1.0, height: 1.0)

    window.level = savedLevel ?? .normal
    if let savedCollectionBehavior = savedCollectionBehavior {
      window.collectionBehavior = savedCollectionBehavior
    }
    window.titleVisibility = savedTitleVisibility ?? .visible
    window.titlebarAppearsTransparent = savedTitlebarAppearsTransparent ?? false
    window.isMovableByWindowBackground = savedIsMovableByWindowBackground ?? false
    setStandardWindowButtonsHidden(false, on: window)

    let restoredMinSize = savedMinSize ?? Self.normalFallbackMinSize
    let restoredContentMinSize = savedContentMinSize ?? Self.normalFallbackMinSize
    if let restoredFrame = savedFrame {
      window.setFrame(restoredFrame, display: true, animate: true)
    }
    window.minSize = restoredMinSize
    window.contentMinSize = restoredContentMinSize

    clearSavedState()
  }

  func startWindowDrag() {
    if let event = NSApp.currentEvent {
      window?.performDrag(with: event)
    }
  }

  func isMiniPlayer() -> Bool {
    return miniPlayerActive
  }

  private func applyMiniPlayer(on window: NSWindow, width: Double, height: Double) {
    if !miniPlayerActive {
      savedFrame = window.frame
      savedMinSize = window.minSize
      savedContentMinSize = window.contentMinSize
      savedLevel = window.level
      savedCollectionBehavior = window.collectionBehavior
      savedTitleVisibility = window.titleVisibility
      savedTitlebarAppearsTransparent = window.titlebarAppearsTransparent
      savedIsMovableByWindowBackground = window.isMovableByWindowBackground
    }
    miniPlayerActive = true

    window.contentMinSize = Self.miniMinSize
    window.minSize = Self.miniMinSize
    window.aspectRatio = NSSize(width: 16, height: 9)
    window.level = .floating

    var behavior = window.collectionBehavior
    behavior.remove(.fullScreenPrimary)
    behavior.remove(.fullScreenDisallowsTiling)
    behavior.insert(.canJoinAllSpaces)
    behavior.insert(.fullScreenAuxiliary)
    window.collectionBehavior = behavior

    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isMovableByWindowBackground = true
    setStandardWindowButtonsHidden(true, on: window)

    let clampedWidth = max(Double(Self.miniMinSize.width), width)
    let clampedHeight = max(Double(Self.miniMinSize.height), height)
    let targetSize = NSSize(width: CGFloat(clampedWidth), height: CGFloat(clampedHeight))
    let targetOrigin: NSPoint
    if let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame {
      targetOrigin = NSPoint(
        x: visibleFrame.maxX - targetSize.width - Self.screenMargin,
        y: visibleFrame.minY + Self.screenMargin
      )
    } else {
      targetOrigin = window.frame.origin
    }

    let targetFrame = NSRect(origin: targetOrigin, size: targetSize)
    window.setFrame(targetFrame, display: true, animate: true)
  }

  private func setStandardWindowButtonsHidden(_ hidden: Bool, on window: NSWindow) {
    window.standardWindowButton(.closeButton)?.isHidden = hidden
    window.standardWindowButton(.miniaturizeButton)?.isHidden = hidden
    window.standardWindowButton(.zoomButton)?.isHidden = hidden
  }

  private func cancelPendingFullScreenTransition() {
    if let observer = fullScreenExitObserver {
      NotificationCenter.default.removeObserver(observer)
      fullScreenExitObserver = nil
    }
    fullScreenFallbackWorkItem?.cancel()
    fullScreenFallbackWorkItem = nil
  }

  private func clearSavedState() {
    savedFrame = nil
    savedMinSize = nil
    savedContentMinSize = nil
    savedLevel = nil
    savedCollectionBehavior = nil
    savedTitleVisibility = nil
    savedTitlebarAppearsTransparent = nil
    savedIsMovableByWindowBackground = nil
  }
}
