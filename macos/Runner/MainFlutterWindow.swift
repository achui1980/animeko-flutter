// macos/Runner/MainFlutterWindow.swift
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var airPlayCastEngine: AirPlayCastEngine?
  private var airPlayButtonOverlay: AirPlayButtonOverlay?
  private var desktopWindowBridge: DesktopWindowBridge?
  private var nowPlayingBridge: NowPlayingBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let minWindowSize = NSSize(width: 900, height: 620)
    let defaultWindowSize = NSSize(width: 1200, height: 780)
    var initialFrame = self.frame
    let shouldResizeAndCenter =
      initialFrame.size.width < minWindowSize.width ||
      initialFrame.size.height < minWindowSize.height
    if shouldResizeAndCenter {
      if let visibleFrame = (self.screen ?? NSScreen.main)?.visibleFrame {
        initialFrame.size = NSSize(
          width: max(minWindowSize.width, min(defaultWindowSize.width, visibleFrame.width)),
          height: max(minWindowSize.height, min(defaultWindowSize.height, visibleFrame.height))
        )
      } else {
        initialFrame.size = defaultWindowSize
      }
    }

    self.contentViewController = flutterViewController
    self.minSize = minWindowSize
    self.contentMinSize = minWindowSize
    self.setFrame(initialFrame, display: true)
    if shouldResizeAndCenter {
      self.center()
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    let messenger = flutterViewController.engine.binaryMessenger
    let methodChannel = FlutterMethodChannel(name: "animeko/airplay_cast", binaryMessenger: messenger)
    let eventChannel = FlutterEventChannel(name: "animeko/airplay_cast_events", binaryMessenger: messenger)

    let engine = AirPlayCastEngine(methodChannel: methodChannel)
    let overlay = AirPlayButtonOverlay(
      parentWindow: self,
      flutterView: flutterViewController.view,
      player: engine.player
    )
    overlay.onPickerVisibilityChanged = { [weak engine] isOpen in
      engine?.emitPickerState(isOpen: isOpen)
    }

    // `setButtonFrame`/`setButtonVisible` control the native floating AirPlay
    // overlay and are intercepted here rather than forwarded to
    // `AirPlayCastEngine`, which owns playback (`prepareCast`/`clearPreparedCast`/
    // `startCast`/`play`/`pause`/`seek`).
    methodChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "setButtonFrame":
        guard let args = call.arguments as? [String: Any],
          let x = args["x"] as? Double, let y = args["y"] as? Double,
          let width = args["width"] as? Double, let height = args["height"] as? Double
        else {
          result(FlutterError(code: "bad_args", message: "setButtonFrame requires x, y, width, height", details: nil))
          return
        }
        overlay.setFrame(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
        result(nil)
      case "setButtonVisible":
        guard let args = call.arguments as? [String: Any], let visible = args["visible"] as? Bool else {
          result(FlutterError(code: "bad_args", message: "setButtonVisible requires visible", details: nil))
          return
        }
        overlay.setVisible(visible)
        result(nil)
      default:
        engine.handle(call, result: result)
      }
    }
    eventChannel.setStreamHandler(engine)

    self.airPlayCastEngine = engine
    self.airPlayButtonOverlay = overlay
    self.desktopWindowBridge = DesktopWindowBridge(window: self, messenger: messenger)
    self.nowPlayingBridge = NowPlayingBridge(messenger: messenger)

    super.awakeFromNib()
  }
}
