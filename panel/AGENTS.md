# Panel guidance

## Dart imports

For panel APIs and external runtime dependencies, use the main package barrel:

```dart
import "package:typewriter_panel/typewriter_panel.dart";
```

Import Skir declarations and runtime APIs through their separate named library:

```dart
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart" as skir;
```

Keep dependency exports and collision names in `lib/dependencies.dart`. Keep
generated protocol exports in the Skir library. These library boundaries own
the direct dependency imports. Generated files retain their generator imports.
Testing and Widgetbook tools stay in their own packages and may be imported
directly. Do not add individual panel imports or named runtime imports to
consumer files.

## Module boundaries

The panel's modules and their allowed dependencies are declared in
`testkit/lib/src/support/architecture/module_graph.dart`. A module may use the modules below
it, never above it or beside it. When code needs something from above, move the concept down
to its true owner or let the upper module pass it in (a parameter, an inherited widget, or a
provider override in the composition root). `test/architecture/module_graph_test.dart` names
every violating file, line and symbol.

## Dart and widgets

- Prefer generated Riverpod providers and Freezed models, including unions. Use manual
  providers or classes when generation cannot express the behaviour or a model must be
  mutable. Never use typedef record aliases. Use `mapUnready` to preserve values on reload.
- Prefer extensions on natural receivers. Reserve top-level functions for factories,
  entry points and coordination.
- Prefer `HookConsumerWidget` or `HookWidget` and hooks for state and lifecycle. Always use
  block bodies for `build`. Watch providers in build and use `ref.read` only in callbacks.
- Make every interaction usable by keyboard alone. Preserve visible focus and support
  navigation, activation, editing, confirmation, cancellation and exit. Reuse existing
  Intents so shortcuts share enablement and action paths.
- Include a [Widgetbook story](widgetbook/AGENTS.md) with every new UI component.

## Tests

`cargo xtask check panel panel-app` covers Flutter analysis and tests across the app,
testkit and Widgetbook. The app tests run under `panel-app`. Leave zero issues, including infos.

Import `package:typewriter_testkit/testing.dart`. Start widget tests with
`tester.pumpPanel([traits], at: ...)`, which runs the real app router, theme and
shortcuts over fakes the traits configure. Read and act through its drivers, which
find controls by semantics, and wait with `eventually`. Story data lives in
`widgetbook/lib/data/`, not in the testkit.
