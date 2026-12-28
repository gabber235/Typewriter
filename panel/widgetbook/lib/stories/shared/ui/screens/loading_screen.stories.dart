import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/members/membership_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

enum _Shown {
  loading("Loading"),
  page("Page"),
  empty("Empty"),
  failed("Failed");

  const _Shown(this.label);

  final String label;
}

/// The whole panel while it waits for its connection, and what comes after
/// that. Press the buttons below to see it go from any of these to any other.
/// The page can also be used, and Retry connects again.
@widgetbook.UseCase(
  name: "Loading, page, empty and failed",
  type: LoadingScreen,
  path: "Building blocks/Loading, empty and error",
)
Widget loadingScreenUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    membershipService(
      roles: storyRoles,
      members: storyMembers(Generator(1), 4),
    ),
    _SwitchedConnection(storyJoinRequests(Generator(1), 7)),
  ],
  at: PanelLocation.route(
    organizationPage(MembersRoute(children: [const JoinRequestsRoute()])),
  ),
  states: WorldStates(
    names: [for (final shown in _Shown.values) shown.label],
    current: (ref) => switch (ref.watch(natsLifecycleProvider)) {
      NatsConnecting() || NatsReconnecting() => _Shown.loading,
      NatsConnected() => ref.watch(_emptyProvider) ? _Shown.empty : _Shown.page,
      NatsFailed() || NatsClosed() => _Shown.failed,
    }.index,
    go: (world, state) => world.container
        .read(_emptyProvider.notifier)
        .go(world.nats, _Shown.values[state]),
  ),
);

final _emptyProvider = NotifierProvider<_Empty, bool>(_Empty.new);

/// Whether the page has nothing on it, and the connection in front of it. The
/// page stays as it is while something else covers it.
class _Empty extends Notifier<bool> {
  /// How long a server takes to answer a retry.
  static const _connects = Duration(milliseconds: 2400);

  Timer? _answer;

  @override
  bool build() {
    ref.onDispose(() => _answer?.cancel());
    return false;
  }

  void go(FakeNats nats, _Shown shown) {
    _answer?.cancel();
    switch (shown) {
      case _Shown.loading:
        nats.move(const NatsConnectionState.connecting());
      case _Shown.page || _Shown.empty:
        state = shown == _Shown.empty;
        nats.reconnect();
      case _Shown.failed:
        nats
          ..disconnect()
          // The next one, after Retry, connects before it is there.
          ..openIn(const NatsConnectionState.connecting());
    }
  }

  void answerRetry(FakeNats nats) {
    _answer?.cancel();
    _answer = Timer(_connects, nats.reconnect);
  }
}

/// Join requests that come and go, and a connection that starts out waiting
/// and answers a retry after a moment.
final class _SwitchedConnection extends Trait {
  const _SwitchedConnection(this.requests);

  final List<skir.OrganizationJoinRequest> requests;

  @override
  Slot get slot => Slot.connection;

  @override
  String get description => "a connection the story switches";

  @override
  void applyTo(WorldBuilder world) {
    world.overrides.add(
      visibleOrganizationJoinRequestsProvider.overrideWith(
        (ref) => AsyncData(ref.watch(_emptyProvider) ? const [] : requests),
      ),
    );
    world.onStart((world) {
      world.nats.openIn(const NatsConnectionState.connecting());
      world.container.listen(natsProvider, (before, now) {
        // Only Retry opens another connection.
        if (before?.value == null || before?.value == now.value) return;
        world.container.read(_emptyProvider.notifier).answerRetry(world.nats);
      });
    });
  }
}
