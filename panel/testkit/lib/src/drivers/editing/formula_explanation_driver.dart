import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";
import "package:typewriter_testkit/src/drivers/semantics.dart";

/// What is said about a place of a formula.
final class FormulaExplanationDriver extends ComponentDriver {
  FormulaExplanationDriver(super.tester);

  /// The lines of the explanation, or null while there is none.
  List<String>? get lines {
    final shown = semanticsLabeled(formulaExplanationSemanticLabel).lastOrNull;
    if (shown == null) return null;
    return [
      for (final line in shown.descendants)
        if (line.spoken.isNotEmpty) line.spoken,
    ];
  }

  /// Asks about the caret of the focused formula.
  Future<void> ask() async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await answered();
  }

  /// Waits until typing or a mouse paused long enough to be answered.
  Future<void> answered() async {
    await tester.pump(const Duration(milliseconds: 400));
    await settle();
  }
}

/// The explanation of a formula on the panel.
extension FormulaExplanationOnPanel on PanelDriver {
  FormulaExplanationDriver get explanation => FormulaExplanationDriver(tester);
}
