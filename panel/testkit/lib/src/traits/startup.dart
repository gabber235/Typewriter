import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// A service the panel needs before it shows anything.
enum StartupDependency {
  /// The trace exporter.
  telemetry,

  /// The endpoint the NATS credentials come from.
  credentials,

  /// The identity provider that restores the session.
  identityProvider,
}

/// [dependency] is unreachable for the first [times] attempts the panel makes
/// to start, then answers. The credentials and the identity provider fail with
/// [failure] instead when there is one.
Trait unreachableAtStartup(
  StartupDependency dependency, {
  int times = 1,
  Object? failure,
}) => _UnreachableAtStartup(dependency, times, failure);

final class _UnreachableAtStartup extends Trait {
  const _UnreachableAtStartup(this.dependency, this.times, this.failure);

  final StartupDependency dependency;
  final int times;
  final Object? failure;

  @override
  Slot get slot => const Slot("startup");

  @override
  String get description => "unreachableAtStartup($dependency, times: $times)";

  @override
  void applyTo(WorldBuilder world) {
    if (failure case final failure?) {
      world.onStart((world) => world.session.startupFailure = failure);
    }
    switch (dependency) {
      case StartupDependency.telemetry:
        var failures = times;
        world.overrides.add(
          panelTelemetryProvider.overrideWith((ref) async {
            if (failures > 0) {
              failures--;
              throw StateError("The trace exporter is unreachable");
            }
            return const NoopPanelTelemetry();
          }),
        );
      case StartupDependency.credentials:
        world.onStart((world) => world.session.credentialFailures = times);
      case StartupDependency.identityProvider:
        world.onStart(
          (world) => world.session.identityProviderFailures = times,
        );
    }
  }
}

/// Every startup dependency takes [wait] to answer, at startup and at every
/// later reload.
Trait slowStartup(Duration wait) => _SlowStartup(wait);

final class _SlowStartup extends Trait {
  const _SlowStartup(this.wait);

  final Duration wait;

  @override
  Slot get slot => const Slot("startup");

  @override
  String get description => "slowStartup($wait)";

  @override
  void applyTo(WorldBuilder world) {
    world.overrides.add(
      panelTelemetryProvider.overrideWith((ref) async {
        await Future<void>.delayed(wait);
        return const NoopPanelTelemetry();
      }),
    );
    world.onStart((world) => world.session.latency = wait);
  }
}
