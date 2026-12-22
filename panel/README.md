# Typewriter panel

The Flutter app people use to build Typewriter content, with a test kit in `testkit/` and a component
catalog in `widgetbook/`.

From the repository root:

- `cargo xtask generate` makes the generated Dart sources, which are not in Git.
- `cargo xtask check panel panel-app` analyses and tests everything here.
- `cargo xtask e2e panel-web` runs the user journeys in Chrome.
