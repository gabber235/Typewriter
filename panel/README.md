# Typewriter panel

The Flutter app people use to build Typewriter content, with a test kit in `testkit/` and a component
catalog in `widgetbook/`.

From the repository root:

- `cargo xtask generate panel panel-app` prepares the app, test kit, Widgetbook and test fixtures.
  The checks below generate their own inputs automatically.
- `cargo xtask test <file>` runs the tests you work on, and `cargo xtask ready` says whether a change is done.
- `cargo xtask e2e panel-web` runs the user journeys in Chrome.
