import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

enum _Shown {
  loading("Loading"),
  page("Page"),
  empty("Nobody waiting"),
  failed("Failed");

  const _Shown(this.label);

  final String label;
}

/// The whole panel while it waits for its connection, and what comes after
/// that. Press the buttons below to see it go from any of these to any other.
/// The page can also be used. A panel that failed keeps trying by itself, and
/// no attempt works until another button is pressed.
@widgetbook.UseCase(
  name: "Loading, page and failed",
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
  at: PanelLocation.route(organizationPage(const PeopleRoute())),
  states: WorldStates(
    names: [for (final shown in _Shown.values) shown.label],
    current: (ref) => ref.watch(_switchedProvider).shown.index,
    go: (world, state) => world.container
        .read(_switchedProvider.notifier)
        .go(world.nats, _Shown.values[state]),
  ),
);

/// What the story shows, and whether nobody waits on the page behind it. The page
/// stays as it is while something else covers it.
final class _Switched {
  const _Switched(this.shown, {required this.empty});

  final _Shown shown;
  final bool empty;
}

final _switchedProvider = NotifierProvider<_Switch, _Switched>(_Switch.new);

class _Switch extends Notifier<_Switched> {
  /// How long an attempt takes to fail.
  static const _attempt = Duration(milliseconds: 2400);

  Timer? _answer;

  @override
  _Switched build() {
    ref.onDispose(() => _answer?.cancel());
    return const _Switched(_Shown.loading, empty: false);
  }

  void go(FakeNats nats, _Shown shown) {
    _answer?.cancel();
    state = _Switched(
      shown,
      empty: switch (shown) {
        _Shown.page => false,
        _Shown.empty => true,
        _Shown.loading || _Shown.failed => state.empty,
      },
    );
    switch (shown) {
      case _Shown.loading:
        // A panel that failed only loads again once it was connected.
        nats.reconnect();
        _answer = Timer(
          const Duration(milliseconds: 50),
          () => nats.move(const NatsConnectionState.connecting()),
        );
      case _Shown.page || _Shown.empty:
        nats.reconnect();
      case _Shown.failed:
        _fail(nats);
    }
  }

  /// The panel opened another connection. One that a failed panel still opens
  /// just after another button was pressed changes nothing.
  void attempted(FakeNats nats) {
    if (state.shown != _Shown.failed) return;
    _answer?.cancel();
    _answer = Timer(_attempt, () => _fail(nats));
  }

  void _fail(FakeNats nats) => nats
    ..disconnect()
    // The next attempt takes its time as well.
    ..openIn(const NatsConnectionState.connecting());
}

/// Join requests that come and go, and a connection that starts out waiting.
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
        (ref) =>
            AsyncData(ref.watch(_switchedProvider).empty ? const [] : requests),
      ),
    );
    world.onStart((world) {
      world.nats.openIn(const NatsConnectionState.connecting());
      world.container.listen(natsProvider, (before, now) {
        if (before?.value == null || before?.value == now.value) return;
        world.container.read(_switchedProvider.notifier).attempted(world.nats);
      });
    });
  }
}
