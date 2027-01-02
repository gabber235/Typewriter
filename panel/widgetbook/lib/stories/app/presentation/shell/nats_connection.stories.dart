import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Everything the panel shows from its first moment until it is connected, and
/// when it loses that connection again.
///
/// Each state is reached the way it is in reality. The first four load the
/// panel again, and the others happen to the panel that is there. While the
/// server is away every attempt fails after a moment, and "Connected" gives it
/// back, so the next attempt works.
@widgetbook.UseCase(
  name: "Connecting to Typewriter",
  type: RequiredNatsConnection,
  path: "Signing in/Sign in and connect",
)
Widget connectingUseCase(BuildContext context) => const _Connecting();

enum _State {
  start("Starting up"),
  slow("Takes long"),
  newVersion("New version"),
  broken("Could not start"),
  connected("Connected"),
  lost("Connection lost"),
  unreachable("Can't be reached"),
  refused("Sign in again");

  const _State(this.label);

  final String label;

  /// Whether it can only happen while the panel loads.
  bool get atStart => switch (this) {
    start || slow || newVersion || broken => true,
    connected || lost || unreachable || refused => false,
  };
}

class _Connecting extends HookWidget {
  const _Connecting();

  @override
  Widget build(BuildContext context) {
    final state = useState(_State.start);
    final unsaved = useState(false);
    // Loading the panel again makes another one.
    final load = useState(0);
    final server = useMemoized(() => _Server(state.value), [load.value]);
    useEffect(() => server.leave, [server]);

    void go(_State next) {
      final loads = next.atStart || state.value.atStart && !server.connects;
      state.value = next;
      loads ? load.value++ : server.go(next);
    }

    // The controls stand outside of the panel, which starts and fails below
    // them, so they need an app of their own.
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Theme.of(context).brightness),
      home: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: Story([
                signedIn(ada, organization: acme),
                server,
                if (unsaved.value) unsavedWork,
              ], key: ValueKey(load.value)),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.all(context.spacing.space3),
              child: Switchboard(
                states: [for (final state in _State.values) state.label],
                state: state.value.index,
                onChanged: (index) => go(_State.values[index]),
                more: [
                  ToggleChip(
                    label: "Unsaved work",
                    selected: unsaved.value,
                    onChanged: (on) {
                      unsaved.value = on;
                      // Work is only lost with the panel it was done in.
                      on ? server.work() : load.value++;
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The server of the story, which takes its time and can go away.
final class _Server extends Trait {
  _Server(this._state);

  static const _loads = Duration(milliseconds: 1600);
  static const _answers = Duration(milliseconds: 1400);

  _State _state;
  World? _world;
  Timer? _due;

  /// Whether this start gets as far as a connection.
  bool get connects => switch (_state) {
    _State.slow || _State.newVersion || _State.broken => false,
    _ => true,
  };

  /// The panel of this server is gone.
  void leave() => _due?.cancel();

  @override
  Slot get slot => const Slot("server");

  @override
  String get description => "the server of the story";

  @override
  void applyTo(WorldBuilder world) {
    world.overrides.add(
      panelTelemetryProvider.overrideWith((ref) async {
        if (_state == _State.slow) await Completer<void>().future;
        await Future<void>.delayed(_loads);
        if (_state == _State.broken) throw StateError("Tracing is broken");
        return const NoopPanelTelemetry();
      }),
    );
    world.onStart((world) {
      _world = world;
      world.session.latency = _loads;
      if (_state == _State.newVersion) {
        world.session
          ..startupFailure = ApiException.unknownResponseMessage()
          ..credentialFailures = 1000;
      }
      world.nats.openIn(const NatsConnecting());
      // Every attempt is a client of its own.
      world.container.listen(natsProvider, (last, next) {
        if (next.value != null && next.value != last?.value) {
          _due?.cancel();
          _due = Timer(_answers, _answer);
        }
      });
    });
  }

  /// Somebody edits something in the panel that is there.
  void work() => _world?.container
      .read(localWorkProvider.notifier)
      .register(UnsavedWork());

  /// Something happens to the panel that is there.
  void go(_State state) {
    _state = state;
    final nats = _world?.nats;
    if (nats == null || !nats.connected) return;
    // An attempt that runs gets its answer when it is due.
    if (nats.connection.connectionState is NatsConnecting) return;
    if (state == _State.connected &&
        nats.connection.connectionState is NatsFailed) {
      // The next attempt finds the server.
      return;
    }
    _answer();
  }

  void _answer() {
    final nats = _world!.nats;
    if (!nats.connected) return;
    NatsClientException failure(NatsFailureKind kind) =>
        NatsClientException(kind: kind, message: kind.safeDescription);
    nats.connection.setConnectionState(switch (_state) {
      _State.lost => NatsReconnecting(failure(NatsFailureKind.unavailable)),
      _State.unreachable => NatsFailed(failure(NatsFailureKind.unavailable)),
      _State.refused => NatsFailed(failure(NatsFailureKind.authentication)),
      _ => const NatsConnected(),
    });
  }
}
