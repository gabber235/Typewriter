/// The panel's module layering, its widgets and the analyzer scans that check
/// them, for the architecture tests. The module scan reads the panel's lib/
/// folder from the working directory, so it runs only under `flutter test` in
/// the panel.
library;

export "src/support/architecture/command_scan.dart";
export "src/support/architecture/dart_sdk.dart";
export "src/support/architecture/imports.dart";
export "src/support/architecture/module_graph.dart";
export "src/support/architecture/module_parse_scan.dart";
export "src/support/architecture/module_scan.dart";
export "src/support/architecture/panel_widgets.dart";
export "src/support/architecture/parameter_scan.dart";
