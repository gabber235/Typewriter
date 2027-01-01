import Cocoa
import FlutterMacOS

/// Lets the panel rest while its window is parked at the edge of a screen.
///
/// A tiling window manager such as AeroSpace hides the windows of its other
/// workspaces there, with one point left on the screen. macOS calls such a
/// window visible, so Flutter would go on drawing every frame of it. This can go
/// once Flutter sees by itself that nobody can look at such a window.
final class ParkedWindowWatch {
  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    self.messenger = messenger
    let changes: [(Notification.Name, Any?)] = [
      (NSWindow.didMoveNotification, window),
      (NSWindow.didResizeNotification, window),
      (NSApplication.didChangeScreenParametersNotification, nil),
      // Flutter tells its own state on these, and does not know of parking.
      (NSApplication.didBecomeActiveNotification, nil),
      (NSApplication.didResignActiveNotification, nil),
      (NSApplication.didChangeOcclusionStateNotification, nil),
    ]
    for (name, object) in changes {
      NotificationCenter.default.addObserver(
        self, selector: #selector(changed), name: name, object: object)
    }
    changed()
  }

  /// Nobody can use a window of which less than this is on a screen, in points.
  private static let sliver: CGFloat = 8

  private weak var window: NSWindow?
  private let messenger: FlutterBinaryMessenger
  private var parked = false

  static func isParked(_ window: NSRect, on screens: [NSRect]) -> Bool {
    !screens.contains { screen in
      let shown = screen.intersection(window)
      return shown.width >= sliver && shown.height >= sliver
    }
  }

  @objc private func changed() {
    // Flutter listens to the same notifications, and has to speak first.
    DispatchQueue.main.async { [weak self] in self?.tell() }
  }

  private func tell() {
    guard let window else { return }
    let before = parked
    parked = Self.isParked(window.frame, on: NSScreen.screens.map(\.frame))
    if parked {
      send("hidden")
    } else if before {
      // The way Flutter itself tells them apart.
      let seen = NSApp.occlusionState.contains(.visible)
      send(seen ? (NSApp.isActive ? "resumed" : "inactive") : "hidden")
    }
  }

  private func send(_ state: String) {
    messenger.send(
      onChannel: "flutter/lifecycle", message: Data("AppLifecycleState.\(state)".utf8))
  }
}
