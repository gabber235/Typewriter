import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/user_service.dart";

/// The signed in user's own organizations and join requests come from
/// [service], which keeps every change the panel makes to them.
///
/// Unlike `userBackend` it answers every command by itself, after the world's
/// latency. The organizations the user signed in with are not part of it.
Trait userService(FakeUserService service) => _UserService(service);

final class _UserService extends Trait {
  const _UserService(this.service);

  final FakeUserService service;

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
        service
          ..latency = world.latency
          ..serve(started.nats, user: user.id);
      });
  }
}
