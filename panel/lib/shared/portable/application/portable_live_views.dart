import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a presentation sees and hears of the running game. Its host supplies
/// this, since only the host knows the Realm and the player the user chose.
/// Both widgets ask for nothing once they are unmounted.
abstract interface class PortableLiveViews {
  /// Builds with what the engines know of [values] now.
  Widget watch(
    skir.WatchedValues values,
    Widget Function(BuildContext context, skir.WatchedState state) builder,
  );

  /// The control with which the user follows the chosen player from this pane.
  /// [onPick] gets each of the [events] that player causes meanwhile, once.
  Widget follow(
    List<skir.TypeDefinitionId> events,
    ValueChanged<skir.DataValue> onPick,
  );
}
