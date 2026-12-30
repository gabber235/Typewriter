import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/services_service.dart";
import "package:typewriter_testkit/src/doubles/user_service.dart";

/// The signed in user's own organizations and join requests come from
/// [service], which keeps every change the panel makes to them.
///
/// Unlike `userBackend` it answers every command by itself, after the world's
/// latency. The organizations the user signed in with are not part of it.
///
/// [services] is what runs in the open organization, for a page that tells
/// about both.
Trait userService(FakeUserService service, {FakeServicesService? services}) =>
    _UserService(service, services);

final class _UserService extends Trait {
  const _UserService(this.service, this.services);

  final FakeUserService service;
  final FakeServicesService? services;

  @override
  Slot get slot => const Slot("backend");

  @override
  String get description => "userService";

  @override
  void applyTo(WorldBuilder world) {
    world
      ..organizationDoubles = false
      ..onStart((started) {
        final user = world.user;
        if (user == null) return;
        // The organizations are what [service] says, so it answers last.
        services
          ?..latency = world.latency
          ..serve(
            started.nats,
            user: user.id,
            organizations: service.organizations,
          );
        service
          ..latency = world.latency
          ..serve(started.nats, user: user.id);
      });
  }
}
