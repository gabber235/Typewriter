import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/window_bar.dart";

/// The window of a tablet, where the panel collapses its side panels.
const compactWindow = Size(800, 1000);

/// The panel renders in a compact window.
const Trait compact = _Window(compactWindow, "compact");

/// The panel renders in a window of [size].
Trait window(Size size) => _Window(size, "window($size)");

final class _Window extends Trait {
  const _Window(this.size, this.description);

  final Size size;

  @override
  final String description;

  @override
  Slot get slot => Slot.window;

  @override
  void applyTo(WorldBuilder world) => world.window = size;
}

/// The panel is the title bar of its window, with [controls] in it.
Trait windowBar(WindowControls controls) => _WindowBar(controls);

final class _WindowBar extends Trait {
  const _WindowBar(this.controls);

  final WindowControls controls;

  @override
  Slot get slot => Slot.windowBar;

  @override
  String get description => "windowBar($controls)";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    windowBarProvider.overrideWith(() => FakeWindowBar(controls)),
  );
}

/// The user chose the dark theme.
const Trait dark = _Appearance(ThemeMode.dark);

/// The user chose to follow the theme of the system.
const Trait systemTheme = _Appearance(ThemeMode.system);

final class _Appearance extends Trait {
  const _Appearance(this.mode);

  final ThemeMode mode;

  @override
  Slot get slot => Slot.appearance;

  @override
  String get description => "appearance(${mode.name})";

  @override
  void applyTo(WorldBuilder world) => world.themeMode = mode;
}
