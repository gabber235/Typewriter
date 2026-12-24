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
