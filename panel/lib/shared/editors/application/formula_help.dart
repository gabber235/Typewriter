import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a part of a formula gives for the player who is followed right now, in
/// words, or null when nobody is followed or it has no value yet.
typedef FormulaWatcher = Future<String?> Function(
  String source,
  TextRange part,
);

/// A presentation host that knows what the formulas in it give right now.
abstract interface class PortableFormulaValuesHost {
  /// Watches the formula at [at], or null when nobody can.
  FormulaWatcher? formulaWatcher(skir.ValueLocation at);
}

/// Everything a formula field can ask while a person writes in it. Anything
/// that is null cannot be answered there, and the field does without.
final class FormulaHelp {
  const FormulaHelp({this.complete, this.explain, this.watch, this.fix});

  final FormulaCompleter? complete;
  final FormulaExplainer? explain;
  final FormulaWatcher? watch;

  /// Finds changes elsewhere that let the formula have its values.
  final FormulaFixer? fix;
}
