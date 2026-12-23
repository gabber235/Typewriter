import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The resources an operation input field can be filled with.
abstract interface class PortableCandidates implements PortableFoundResources {
  /// Finds the candidates that match [text]; an empty text finds all of them.
  void search(String text);

  /// What a form shows of [candidate], in the row type its search declares and
  /// as the working document has it now; null when it is gone.
  skir.DataValue? rowOf(skir.ResourceId candidate);
}

/// A host whose form fields can be filled with candidates the Realm knows.
abstract interface class PortableCandidateHost {
  /// Opens the candidates behind the search [capability]; null when it is not a
  /// search for candidates. The caller disposes them.
  PortableCandidates? openCandidates(skir.CapabilityId capability);
}
