import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";
import "package:typewriter_testkit/src/drivers/semantics.dart";

/// The list of what can be written at the caret of a formula.
final class FormulaCompletionDriver extends ComponentDriver {
  FormulaCompletionDriver(super.tester);

  /// The entries; only the outermost node of each counts.
  List<SemanticsNode> get _entries => [
    for (final node
        in semanticsLabeled(formulaCompletionsSemanticLabel)
                .lastOrNull
                ?.descendants ??
            const <SemanticsNode>[])
      if (node.isTappable && node.parent?.spoken != node.spoken) node,
  ];

  /// An entry reads its label, then two spaces and its type.
  String _labelOf(SemanticsNode entry) => entry.spoken.split("  ").first;

  /// The labels of the entries, top to bottom; empty while the list is closed.
  List<String> get offered => _entries.map(_labelOf).toList();

  /// The label of the entry that Enter writes, or null.
  String? get highlighted {
    final entry = _entries.firstWhereOrNull(
      (node) =>
          node.getSemanticsData().flagsCollection.isSelected == Tristate.isTrue,
    );
    return entry == null ? null : _labelOf(entry);
  }

  /// Waits until typing paused long enough for the list to be answered.
  Future<void> answered() async {
    await tester.pump(const Duration(milliseconds: 200));
    await settle();
  }

  /// Chooses the entry [label] with a click.
  Future<void> choose(String label) async {
    final entry =
        _entries.firstWhereOrNull((node) => _labelOf(node) == label) ??
        (throw TestFailure("No completion $label; there are $offered"));
    await tester.tapAt(entry.screenRect.center);
    await settle();
  }
}

/// The formula completions on the panel.
extension FormulaCompletionOnPanel on PanelDriver {
  FormulaCompletionDriver get completions => FormulaCompletionDriver(tester);
}
