import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Resources the Realm finds over the saved state with this panel's unsaved
/// edits. It reads them in ranges and reads again when an edit changes what
/// belongs in them; listeners hear of both.
///
/// Once a list showed them, a change that would move its rows waits until the
/// list asks for the new order with [SearchDemand.newOrder].
abstract interface class PortableFoundResources implements Listenable {
  /// The part of the result that is held, in the Realm's order. The row ID of a
  /// resource is its resource ID.
  SearchRanges<skir.ResourceId> get ranges;

  /// Whether [ranges] are in an earlier order than the Realm gives now.
  bool get orderWaits;

  bool get reading;

  /// Why the last read ended without an answer; null when it did not fail.
  String? get failure;

  /// Whether that read failed because this reader may no longer see the
  /// resources, so those found before must go as well.
  bool get lostAccess;

  /// Retires the current search, which then never answers.
  void cancel();

  /// Takes what a list shows and keeps of [ranges]: reads what is near, drops
  /// what is far and shows a new order that was asked for.
  void demand(SearchDemand demand);

  void dispose();
}
