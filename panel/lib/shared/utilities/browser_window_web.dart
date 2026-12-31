import "dart:js_interop";

import "package:typewriter_panel/typewriter_panel.dart";

@JS("window")
external _Window get _window;

extension type _Window._(JSObject _) implements JSObject {
  external _Location get location;
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _Location._(JSObject _) implements JSObject {
  external void reload();
}

Stream<void> platformNetworkReturns() {
  late final StreamController<void> returns;
  final listener = ((JSObject _) => returns.add(null)).toJS;
  returns = StreamController(
    onListen: () => _window.addEventListener("online", listener),
    onCancel: () => _window.removeEventListener("online", listener),
  );
  return returns.stream;
}

void platformReloadPanel() => _window.location.reload();
