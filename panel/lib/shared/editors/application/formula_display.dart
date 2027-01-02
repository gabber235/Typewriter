import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A formula as it is saved, which can read otherwise than it is stored: a
/// thing it names may have another name by now.
@immutable
final class SavedFormula {
  const SavedFormula({
    required this.at,
    required this.source,
    required this.changes,
    required this.observation,
    required this.display,
  });

  final skir.ValueLocation at;

  /// The stored text.
  final String source;

  /// Tells when [observation] may be another one.
  final Listenable changes;

  /// The saved state of now. What the formula reads can have another name in
  /// each of them, also when the formula itself is the same.
  final skir.AuthoringObservationId? Function() observation;

  /// The text with every name as it is now, and where those names stand, or
  /// null when nobody can say.
  final Future<skir.FormulaDisplay?> Function() display;

  @override
  bool operator ==(Object other) =>
      other is SavedFormula &&
      other.at == at &&
      other.source == source &&
      other.changes == changes;

  @override
  int get hashCode => Object.hash(at, source, changes);
}

/// A presentation host that knows how the formulas in it read now.
abstract interface class PortableFormulaDisplayHost {
  /// The saved formula at [at], or null when it reads as it is stored or its
  /// text is not saved yet.
  SavedFormula? savedFormula(skir.ValueLocation at);
}
