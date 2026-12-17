// macos/Runner/AirPlayButtonOverlay.swift
import AVFoundation
import AVKit
import AppKit

/// Hosts an `AVRoutePickerView` inside a transparent, borderless child `NSWindow`
/// layered above the main Flutter window via `NSWindow.addChildWindow(_:ordered:)`.
///
/// Key macOS behaviors handled here:
/// 1. `AVRoutePickerView.player` MUST be bound to `AirPlayCastEngine.player` so
///    picking an AirPlay receiver routes the cast `AVPlayer`'s `AVOutputContext`.
/// 2. `FlutterViewWrapper` on macOS has `isFlipped == false` (bottom-left origin),
///    whereas Flutter's `RenderBox.localToGlobal` reports top-left coordinates.
///    We flip `y` (`flutterView.bounds.height - y - height`) when `!flutterView.isFlipped`.
/// 3. While the system AirPlay route-picking popover is open, we keep the child
///    window ordered in and notify Flutter via `AVRoutePickerViewDelegate` so the
///    3-second player controls auto-hide timer does not tear down the popover.
final class AirPlayButtonOverlay: NSObject, AVRoutePickerViewDelegate {
  var onPickerVisibilityChanged: ((Bool) -> Void)?

  private let routePickerView: AVRoutePickerView
  private let containerView: NSView
  private let overlayWindow: NSWindow
  private weak var parentWindow: NSWindow?
  private weak var flutterView: NSView?

  private var lastFlutterRect: NSRect?
  private var requestedVisible = false
  private var isPopoverPresenting = false
  private var windowObservers: [NSObjectProtocol] = []

  init(parentWindow: NSWindow, flutterView: NSView, player: AVPlayer) {
    self.parentWindow = parentWindow
    self.flutterView = flutterView

    let initialFrame = NSRect(x: 0, y: 0, width: 44, height: 44)

    routePickerView = AVRoutePickerView(frame: initialFrame)
    routePickerView.player = player
    routePickerView.isRoutePickerButtonBordered = false
    routePickerView.setRoutePickerButtonColor(.white, for: .normal)
    routePickerView.setRoutePickerButtonColor(.systemBlue, for: .active)
    routePickerView.setRoutePickerButtonColor(.systemBlue, for: .activeHighlighted)
    routePickerView.setRoutePickerButtonColor(NSColor.white.withAlphaComponent(0.75), for: .normalHighlighted)
    routePickerView.toolTip = "AirPlay 投屏"

    containerView = NSView(frame: initialFrame)
    containerView.wantsLayer = true
    containerView.layer?.backgroundColor = NSColor.clear.cgColor
    containerView.addSubview(routePickerView)

    let window = NSWindow(
      contentRect: initialFrame,
      styleMask: .borderless,
      backing: .buffered,
      defer: false
    )
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = false
    window.collectionBehavior = [.fullScreenAuxiliary, .stationary]
    window.contentView = containerView

    overlayWindow = window
    super.init()

    routePickerView.delegate = self
    parentWindow.addChildWindow(overlayWindow, ordered: .above)
    overlayWindow.orderOut(nil)
    installWindowObservers(for: parentWindow)
  }

  deinit {
    let center = NotificationCenter.default
    for observer in windowObservers {
      center.removeObserver(observer)
    }
  }

  func setFrame(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
    let rect = NSRect(x: x, y: y, width: width, height: height)
    lastFlutterRect = rect
    applyOverlayFrame(for: rect)
  }

  func setVisible(_ visible: Bool) {
    requestedVisible = visible
    updateWindowVisibility()
  }

  // MARK: AVRoutePickerViewDelegate

  func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    isPopoverPresenting = true
    updateWindowVisibility()
    onPickerVisibilityChanged?(true)
  }

  func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    isPopoverPresenting = false
    onPickerVisibilityChanged?(false)
    updateWindowVisibility()
  }

  // MARK: Private helpers

  private func applyOverlayFrame(for topLeftRect: NSRect) {
    guard let flutterView, let parentWindow = flutterView.window else { return }
    guard topLeftRect.width > 0, topLeftRect.height > 0 else { return }

    let viewHeight = flutterView.bounds.height
    let localY = flutterView.isFlipped
      ? topLeftRect.origin.y
      : (viewHeight - topLeftRect.origin.y - topLeftRect.height)
    let localRect = NSRect(
      x: topLeftRect.origin.x,
      y: localY,
      width: topLeftRect.width,
      height: topLeftRect.height
    )

    let windowRect = flutterView.convert(localRect, to: nil)
    let screenRect = parentWindow.convertToScreen(windowRect)
    overlayWindow.setFrame(screenRect, display: true)

    let bounds = NSRect(origin: .zero, size: screenRect.size)
    containerView.frame = bounds
    let pickerWidth: CGFloat = min(28, bounds.width)
    let pickerHeight: CGFloat = min(28, bounds.height)
    routePickerView.frame = NSRect(
      x: (bounds.width - pickerWidth) / 2,
      y: (bounds.height - pickerHeight) / 2,
      width: pickerWidth,
      height: pickerHeight
    )
  }

  private func updateWindowVisibility() {
    guard let parentWindow else {
      overlayWindow.orderOut(nil)
      return
    }
    let shouldShow =
      (requestedVisible || isPopoverPresenting) &&
      parentWindow.isVisible &&
      !parentWindow.isMiniaturized
    if shouldShow {
      if let rect = lastFlutterRect {
        applyOverlayFrame(for: rect)
      }
      if overlayWindow.parent == nil {
        parentWindow.addChildWindow(overlayWindow, ordered: .above)
      }
      overlayWindow.orderFront(nil)
    } else {
      overlayWindow.orderOut(nil)
    }
  }

  private func installWindowObservers(for window: NSWindow) {
    let center = NotificationCenter.default
    let repositionNames: [Notification.Name] = [
      NSWindow.didResizeNotification,
      NSWindow.didMoveNotification,
      NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
    ]
    for name in repositionNames {
      let token = center.addObserver(forName: name, object: window, queue: .main) {
        [weak self] _ in
        guard let self, let rect = self.lastFlutterRect else { return }
        self.applyOverlayFrame(for: rect)
      }
      windowObservers.append(token)
    }

    let minimizeToken = center.addObserver(
      forName: NSWindow.willMiniaturizeNotification,
      object: window,
      queue: .main
    ) { [weak self] _ in
      self?.overlayWindow.orderOut(nil)
    }
    windowObservers.append(minimizeToken)

    let deminimizeToken = center.addObserver(
      forName: NSWindow.didDeminiaturizeNotification,
      object: window,
      queue: .main
    ) { [weak self] _ in
      self?.updateWindowVisibility()
    }
    windowObservers.append(deminimizeToken)
  }
}
