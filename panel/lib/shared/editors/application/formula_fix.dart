import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// The codes of what can be wrong with a formula that a [FormulaFix] may take
/// away.
const fixableFormulaProblems = {"formula_output_sometimes"};

/// A change that takes away what is wrong with a formula, made only once its
/// creator chooses it.
final class FormulaFix {
  const FormulaFix({
    required this.label,
    required this.detail,
    required this.apply,
  });

  final String label;

  /// What else changes, and what is left for the creator to do.
  final String detail;

  /// Makes the change, or answers false when what it was for changed meanwhile.
  final bool Function() apply;
}

/// The fixes for a formula while it reads `source`.
typedef FormulaFixer = Future<List<FormulaFix>> Function(String source);

/// A presentation host that can fix the formulas in it.
abstract interface class PortableFormulaFixHost {
  /// Finds the fixes of the formula at [at], or null when nobody can.
  FormulaFixer? formulaFixer(skir.ValueLocation at);
}
