import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The resources one link can select.
abstract interface class PortableLinkTargets implements PortableFoundResources {
  /// Finds the targets that match [text]; an empty text finds all of them.
  void search(String text);

  /// Whether the link can still select [target] in the current state. Throws
  /// when the Realm gives no answer.
  Future<bool> stillOffers(skir.ResourceId target);
}
