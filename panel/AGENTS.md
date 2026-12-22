# Panel

The Flutter web panel. Check with `cargo xtask check panel panel-app` and leave zero issues, infos
included. Run one test file with `cargo xtask heavy -- flutter test <file>` from `panel/`.

## Imports and modules

- Import everything through one barrel, `package:typewriter_panel/typewriter_panel.dart`. Skir contracts
  are the exception: import `infrastructure/protocols/skir/skir.dart` as `skir`. New dependencies are
  exported in `lib/dependencies.dart`, never imported by the file that needs them. Test and Widgetbook
  packages may be imported directly.
- A module may use the modules below it, never one above or beside it.
  `testkit/lib/src/support/architecture/module_graph.dart` declares the order and a test names every
  violation. When you need something from above, move it down to its true owner or let the upper module
  pass it in.

## Code

- Use generated Riverpod providers and Freezed models. Write one by hand only when generation cannot
  express it or the model must be mutable. Never use a typedef for a record.
- Pass loading and errors on with `mapUnready`. It keeps the current value on screen during a reload.
- Use hooks for state and lifecycle, with a block body for `build`. Watch providers in `build` and use
  `ref.read` only in callbacks.
- Put behaviour in an extension on its natural receiver. Top level functions are for factories, entry
  points and coordination.
- Everything works by keyboard alone, with visible focus. Reuse the existing Intents, so a shortcut and
  its button share one action and one enabled state.
- Every new component gets a [Widgetbook story](widgetbook/AGENTS.md).

## Tests

Import `package:typewriter_testkit/testing.dart` and start with `tester.pumpPanel([traits], at: ...)`. It
runs the real router, theme and shortcuts over fakes that the traits set up. Act and read through its
drivers, and wait with `eventually`.
