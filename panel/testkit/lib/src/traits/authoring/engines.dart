import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// Players with these [names] are connected to the engines of the Realm.
Trait playersOnline(List<String> names) => _PlayersOnline(names);

final class _PlayersOnline extends Trait {
  const _PlayersOnline(this.names);

  final List<String> names;

  @override
  Slot get slot => const Slot("players");

  @override
  String get description => "playersOnline(${names.join(", ")})";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => names.forEach(started.requireEngines.join));
}

/// The user chose the player named [name] in another tab.
Trait remembersPlayer(String name) => _RemembersPlayer(name);

final class _RemembersPlayer extends Trait {
  const _RemembersPlayer(this.name);

  final String name;

  @override
  Slot get slot => const Slot("remembered player");

  @override
  String get description => "remembersPlayer($name)";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireEngines.remember(name));
}

/// The engines let the user see nothing.
const Trait enginesRefuse = _EnginesRefuse();

final class _EnginesRefuse extends Trait {
  const _EnginesRefuse();

  @override
  Slot get slot => const Slot("engine access");

  @override
  String get description => "enginesRefuse";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireEngines.refuses = true);
}

/// Every player accepts an invitation at once.
const Trait invitationsAccepted = _InvitationsAccepted();

final class _InvitationsAccepted extends Trait {
  const _InvitationsAccepted();

  @override
  Slot get slot => const Slot("invitations");

  @override
  String get description => "invitationsAccepted";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireEngines.accepts = true);
}

/// The engines hold [values] of the live [type], the oldest first. Each value
/// is the fields of its record.
Trait liveValues(
  skir.TypeDefinitionId type,
  List<Map<String, skir.DataValue>> values,
) => _LiveValues(type, values);

final class _LiveValues extends Trait {
  const _LiveValues(this.type, this.values);

  final skir.TypeDefinitionId type;
  final List<Map<String, skir.DataValue>> values;

  @override
  Slot get slot => const Slot("live values");

  @override
  String get description => "liveValues(${values.length})";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireEngines.hold(type, values));
}

/// No engine can say what the live values of [type] are, because of [reason].
Trait liveValuesUnreadable(skir.TypeDefinitionId type, String reason) =>
    _LiveValuesUnreadable(type, reason);

final class _LiveValuesUnreadable extends Trait {
  const _LiveValuesUnreadable(this.type, this.reason);

  final skir.TypeDefinitionId type;
  final String reason;

  @override
  Slot get slot => const Slot("live values");

  @override
  String get description => "liveValuesUnreadable($reason)";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (started) => started.requireEngines.failToRead(type, reason),
  );
}
