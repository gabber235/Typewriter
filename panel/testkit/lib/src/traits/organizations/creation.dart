import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// Whether the signed in user may make organizations, which the backend will
/// decide during the closed beta. [creationAccessProvider] changes it while the
/// panel is open.
Trait organizationCreation({required bool allowed}) =>
    _OrganizationCreation(allowed: allowed);

/// What the backend says about creating organizations right now.
final creationAccessProvider = NotifierProvider<CreationAccess, bool>(
  () => CreationAccess(allowed: true),
);

final class CreationAccess extends Notifier<bool> {
  CreationAccess({required this.allowed});

  final bool allowed;

  @override
  bool build() => allowed;

  void allow() => state = true;
}

final class _OrganizationCreation extends Trait {
  const _OrganizationCreation({required this.allowed});

  final bool allowed;

  @override
  Slot get slot => const Slot("organization creation");

  @override
  String get description => "organizationCreation(allowed: $allowed)";

  @override
  void applyTo(WorldBuilder world) => world.overrides.addAll([
    creationAccessProvider.overrideWith(() => CreationAccess(allowed: allowed)),
    mayCreateOrganizationsProvider.overrideWith(
      (ref) => ref.watch(creationAccessProvider),
    ),
  ]);
}
