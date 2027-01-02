import "package:typewriter_panel/typewriter_panel.dart";

/// The title bar of a window that is not there. Only maximizing shows.
class FakeWindowBar extends WindowBar {
  FakeWindowBar(this._controls);

  final WindowControls _controls;

  @override
  WindowControls? build() => _controls;

  @override
  void drag() {}

  @override
  void menu() {}

  @override
  void zoom() => press(WindowButton.maximize);

  @override
  void press(WindowButton button) {
    final now = state;
    if (now == null || button != WindowButton.maximize) return;
    state = now.copyWith(maximized: !now.maximized);
  }
}
