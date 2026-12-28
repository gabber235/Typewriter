import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/members/membership_story.dart";
import "package:widgetbook_workspace/support/story.dart";

enum _Shown {
  loading("Loading"),
  page("Page"),
  empty("Empty"),
  failed("Failed");

  const _Shown(this.label);

  final String label;
}

/// The whole panel while it waits for its connection, and what comes after
/// that. Turn the knob to see the panel go from any of these to any other. The
/// page can also be used, and Retry connects again.
@widgetbook.UseCase(
  name: "Loading, page, empty and failed",
  type: LoadingScreen,
  path: "Building blocks/Loading, empty and error",
)
Widget loadingScreenUseCase(BuildContext context) {
  const label = "State";
  final shown = context.knobs.object.segmented(
    label: label,
    options: _Shown.values,
    initialOption: _Shown.loading,
    labelBuilder: (shown) => shown.label,
  );
  final requests = storyJoinRequests(Generator(1), 7);
  return Story(
    [
      signedIn(ada, organization: acme),
      membershipService(
        roles: storyRoles,
        members: storyMembers(Generator(1), 4),
      ),
      _SwitchedConnection(requests),
    ],
    at: PanelLocation.route(
      organizationPage(MembersRoute(children: [const JoinRequestsRoute()])),
    ),
    live: LiveKnob(
      label: label,
      value: shown,
      apply: (world) {
        world.container.read(_switchedProvider.notifier).show(shown);
        switch (shown) {
          case _Shown.loading:
            world.nats.move(const NatsConnectionState.connecting());
          case _Shown.page || _Shown.empty:
            world.nats.reconnect();
          case _Shown.failed:
            world.nats
              ..disconnect()
              // The next one, after Retry, connects before it is there.
              ..openIn(const NatsConnectionState.connecting());
        }
      },
    ),
  );
}

/// What the panel shows, and whether its page has nothing on it. The page stays
/// as it is while something else covers it.
typedef _Switched = ({_Shown shown, bool empty});

final _switchedProvider = NotifierProvider<_Switch, _Switched>(_Switch.new);

class _Switch extends Notifier<_Switched> {
  @override
  _Switched build() => (shown: _Shown.loading, empty: false);

  void show(_Shown shown) => state = (
    shown: shown,
    empty: switch (shown) {
      _Shown.page => false,
      _Shown.empty => true,
      _Shown.loading || _Shown.failed => state.empty,
    },
  );
}

/// Join requests that come and go with the knob, and a server that answers a
/// retry after a moment.
final class _SwitchedConnection extends Trait {
  const _SwitchedConnection(this.requests);

  final List<skir.OrganizationJoinRequest> requests;

  static const _connects = Duration(milliseconds: 2400);

  @override
  Slot get slot => const Slot("switched connection");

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
      world.container.listen(natsLifecycleProvider, (_, state) {
        if (state is! NatsConnecting) return;
        final shown = world.container.read(_switchedProvider).shown;
        if (shown != _Shown.failed) return;
        Timer(_connects, world.nats.reconnect);
      });
    });
  }
}
