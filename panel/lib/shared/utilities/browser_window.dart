import "browser_window_stub.dart"
    if (dart.library.js_interop) "browser_window_web.dart";

/// Tells each time the browser finds the network again.
///
/// It never tells anything outside of a browser: the desktop has no such
/// message without another package.
Stream<void> networkReturns() => platformNetworkReturns();

/// Loads the panel again, with the version the server has now. Does nothing
/// outside of a browser.
void reloadPanel() => platformReloadPanel();
