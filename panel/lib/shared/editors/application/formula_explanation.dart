import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// What is wrong with `source`, and what its parts are. The places are in
/// `source`, counted in UTF-16 units.
typedef FormulaExplainer = Future<skir.FormulaExplanation> Function(
  String source,
);

/// A presentation host that can say what a formula in it means.
abstract interface class PortableFormulaExplanationHost {
  /// Explains the text of the formula at [at], or null when nobody can.
  FormulaExplainer? formulaExplainer(skir.ValueLocation at);
}
