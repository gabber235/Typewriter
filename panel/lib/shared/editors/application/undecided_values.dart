import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A presentation host that says in plain words why a field cannot be filled in
/// yet, and what is saved in it.
abstract interface class PortableUndecidedValuesHost {
  /// What a person has to do before the field can be filled in, or null when
  /// there is nothing to say yet.
  String? wordsFor(UndecidedType why);

  /// A saved [value] the way a person reads it.
  String describeValue(skir.DataValue value);
}
