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
    required this.observation,
    required this.display,
  });

  final skir.ValueLocation at;

  /// The stored text.
  final String source;

  /// The saved state this was read from. What the formula reads can have
  /// another name in any other.
  final skir.AuthoringObservationId? observation;

  /// The text with every name as it is now, and where those names stand, or
  /// null when nobody can say.
  final Future<skir.FormulaDisplay?> Function() display;

  @override
  bool operator ==(Object other) =>
      other is SavedFormula &&
      other.at == at &&
      other.source == source &&
      other.observation == observation;

  @override
  int get hashCode => Object.hash(at, source, observation);
}

/// A presentation host that knows how the formulas in it read now.
abstract interface class PortableFormulaDisplayHost {
  /// The saved formula at [at], or null when it reads as it is stored or its
  /// text is not saved yet.
  SavedFormula? savedFormula(skir.ValueLocation at);
}
