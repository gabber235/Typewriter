import Cocoa
import FlutterMacOS

/// Lets the top bar of the panel be the title bar of its window.
///
/// The panel draws up to the top edge, behind the buttons of the window. Flutter
/// hears where those are, gets every click beside them, and says when the window
/// should move.
final class WindowBar {
  init(window: NSWindow, flutter: FlutterViewController) {
    self.window = window
    self.flutter = flutter
    channel = FlutterMethodChannel(
      name: "typewriter/window_bar", binaryMessenger: flutter.engine.binaryMessenger)

    window.styleMask.insert(.fullSizeContentView)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    // An empty toolbar makes the title bar as high as the bar of the panel, with
    // the buttons in its middle.
    window.toolbar = NSToolbar()
    window.toolbarStyle = .unified

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "controls": result(self?.controls)
      case "drag":
        self?.drag()
        result(nil)
      case "click":
        self?.click()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(screenChanged), name: name, object: window)
    }
  }

  private weak var window: NSWindow?
  private weak var flutter: FlutterViewController?
  private let channel: FlutterMethodChannel
  private var fullScreen = false

  /// The press that Flutter has now.
  private var press: NSEvent?

  /// How many clicks in a row the newest press makes.
  private var clicks = 0

  /// The room the buttons of the window take, or nil while it has none.
  private var controls: [String: Double]? {
    guard !fullScreen, let last = window?.standardWindowButton(.zoomButton) else { return nil }
    return ["taken": last.convert(last.bounds, to: nil).maxX]
  }

  @objc private func screenChanged(_ notification: Notification) {
    fullScreen = notification.name == NSWindow.willEnterFullScreenNotification
    window?.toolbar?.isVisible = !fullScreen
    channel.invokeMethod("controls", arguments: controls)
  }

  /// Gives Flutter a click in the bar, which macOS would keep for itself.
  func takes(_ event: NSEvent) -> Bool {
    guard let window, let flutter else { return false }
    switch event.type {
    case .leftMouseDown:
      // The first click on a window behind others brings it forward.
      guard window.isKeyWindow, isInBar(event.locationInWindow) else { return false }
      press = event
      clicks = event.clickCount
      flutter.mouseDown(with: event)
    case .leftMouseDragged where press != nil:
      flutter.mouseDragged(with: event)
    case .leftMouseUp where press != nil:
      press = nil
      flutter.mouseUp(with: event)
    default: return false
    }
    return true
  }

  private func isInBar(_ point: NSPoint) -> Bool {
    guard !fullScreen, let window, point.y > window.contentLayoutRect.maxY else { return false }
    let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    return !buttons.compactMap { window.standardWindowButton($0) }.contains {
      $0.convert($0.bounds, to: nil).insetBy(dx: -4, dy: -4).contains(point)
    }
  }

  private func drag() {
    guard let window, let press else { return }
    // macOS keeps the rest of the press, so Flutter has to hear that it ended.
    self.press = nil
    flutter?.mouseUp(with: press)
    window.performDrag(with: press)
  }

  /// Does what the user chose for a double click on a title bar.
  private func click() {
    guard clicks > 0, clicks.isMultiple(of: 2) else { return }
    // A busy app tells of both clicks after the second one, and they make one double click.
    clicks = 0
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "None": break
    case "Minimize": window?.performMiniaturize(nil)
    default: window?.performZoom(nil)
    }
  }
}
