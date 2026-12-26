# Panel

- Import everything through `package:typewriter_panel/typewriter_panel.dart`, and Skir contracts through
  `infrastructure/protocols/skir/skir.dart` as `skir`. Export a new dependency in `lib/dependencies.dart`
  instead of importing it where you need it.
- When the module graph test fails, move the concept down to its true owner or let the upper module pass
  it in.
- Use generated Riverpod providers, Freezed models and hooks. Write one by hand only when generation cannot
  express it. Never use a typedef for a record.
- Pass loading and errors on with `mapUnready`, which keeps the current value on screen during a reload.
- Make everything work by keyboard alone, with visible focus. A shortcut and its button share
  one action and one enabled state.
- When a widget answers a key, offer a command from `lib/shared/shortcuts/command_list.dart` through an
  `ActionShortcut`. When none means the same, add one to its group. A widget that reads raw key events
  asks a fixed command with `read`. Never name a key in a widget, its tooltip included.
- Give every new component a Widgetbook story.
- Start widget tests with `tester.pumpPanel([traits], at: ...)`, never with your own app or provider
  overrides. Act through its drivers and wait with `eventually`.
