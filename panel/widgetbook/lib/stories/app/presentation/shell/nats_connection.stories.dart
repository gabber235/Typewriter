import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

NatsConnectionState _failed(NatsFailureKind kind) => NatsConnectionState.failed(
  NatsClientException(kind: kind, message: kind.safeDescription),
);

final _connections = {
  "Connected": const NatsConnectionState.connected(),
  "Connecting": const NatsConnectionState.connecting(),
  "Access denied": _failed(NatsFailureKind.permission),
  "Incompatible": _failed(NatsFailureKind.protocol),
  "Server unavailable": _failed(NatsFailureKind.unavailable),
  "Connection failed": _failed(NatsFailureKind.unknown),
  "Closed": const NatsConnectionState.closed(),
};

/// What [RequiredNatsConnection] puts in front of the panel for each state
/// of its backend connection. Press the buttons below to see it go from one to
/// the other; once connected a person sees the page itself.
@widgetbook.UseCase(
  name: "Server connection",
  type: RequiredNatsConnection,
  path: "Signing in/Connecting",
)
Widget requiredNatsConnectionUseCase(BuildContext context) => Story(
  [signedIn(ada, organization: acme)],
  states: WorldStates(
    names: _connections.keys.toList(),
    current: (ref) {
      final now = ref.watch(natsLifecycleProvider);
      return _connections.values.toList().indexWhere(
        (state) => state.isLike(now),
      );
    },
    go: (world, state) {
      final closed = world.container.read(natsLifecycleProvider) is NatsClosed;
      world.nats.move(_connections.values.elementAt(state));
      // One that closed never opens again, so another takes its place.
      if (closed) {
        unawaited(world.container.read(natsProvider.notifier).retry());
      }
    },
  ),
);

extension on NatsConnectionState {
  bool isLike(NatsConnectionState other) => switch ((this, other)) {
    (NatsFailed(:final failure), NatsFailed(failure: final now)) =>
      failure.kind == now.kind,
    _ => runtimeType == other.runtimeType,
  };
}
