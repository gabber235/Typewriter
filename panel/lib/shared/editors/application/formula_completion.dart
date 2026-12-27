import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// What a creator can write at `caret`, counted in UTF-16 units, of `source`,
/// the best first. The places to replace are in `source`.
typedef FormulaCompleter = Future<List<skir.FormulaCompletion>> Function(
  String source,
  int caret,
);

/// A presentation host that knows what a formula in it can read.
abstract interface class PortableFormulaCompletionHost {
  /// Completes the text of the formula at [at], or null when nobody can.
  FormulaCompleter? formulaCompleter(skir.ValueLocation at);
}
