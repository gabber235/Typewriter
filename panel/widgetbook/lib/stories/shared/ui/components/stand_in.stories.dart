import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// A place in a page, which goes from any of its states to any other. The shapes
/// are those of what really stands there.
@widgetbook.UseCase(
  name: "In a page",
  type: StandIn,
  path: "Building blocks/Loading, empty and error",
)
Widget standInUseCase(BuildContext context) => Story(
  const [_StoryRoles()],
  at: PanelLocation.component(
    _Place(
      content: context.knobs.object.dropdown(
        label: "Content",
        options: _Content.values,
        labelBuilder: (content) => content.label,
      ),
      small: context.knobs.boolean(label: "In a small place"),
    ),
  ),
);

enum _Content {
  people("People", "Nobody here yet", "Invite someone to work with you."),
  services(
    "Services",
    "No services connected",
    "Start a Typewriter service and enter its token above.",
  ),
  page("A page", "Nothing on this page yet", "Add what happens here.");

  const _Content(this.label, this.empty, this.advice);

  final String label;
  final String empty;
  final String advice;

  Widget get sample => switch (this) {
    people => const PeopleSample(),
    services => const ServicesSample(),
    page => const ResourceSample(),
  };

  /// What really loaded.
  Widget get loaded => switch (this) {
    people => const _People(),
    _ => sample,
  };
}

class _People extends HookWidget {
  const _People();

  @override
  Widget build(BuildContext context) {
    final people = useMemoized(
      () => People(
        requests: const [],
        members: storyMembers(Generator(1), 12),
        links: const [],
        roles: storyRoles,
      ),
    );
    return CustomScrollView(
      primary: false,
      slivers: [PeopleList(people: people)],
    );
  }
}

/// The roles that members of the story have.
final class _StoryRoles extends Trait {
  const _StoryRoles();

  @override
  Slot get slot => const Slot("roles");

  @override
  String get description => "the roles of an organization";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    organizationRolesProvider.overrideWithBuild(
      (ref, notifier) => Stream.value(storyRoles),
    ),
  );
}

class _Place extends HookWidget {
  const _Place({required this.content, required this.small});

  final _Content content;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final state = useState(0);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.all(context.spacing.space4),
          child: Switchboard(
            states: const ["Loading", "Content", "Empty", "Failed"],
            state: state.value,
            onChanged: (next) => state.value = next,
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: Container(
              constraints: small
                  ? const BoxConstraints(maxWidth: 320, maxHeight: 200)
                  : const BoxConstraints(maxWidth: 1100),
              padding: EdgeInsets.symmetric(horizontal: context.spacing.space4),
              child: StateSwitch(
                content: state.value == 1 ? content.loaded : null,
                cover: switch (state.value) {
                  0 => Shimmer(
                    label: content.label,
                    fades: true,
                    child: content.sample,
                  ),
                  1 => null,
                  2 => StandIn(
                    title: content.empty,
                    text: content.advice,
                    behind: content.sample,
                  ),
                  _ => ErrorScreen(
                    title: "${content.label} did not load",
                    details: "The Realm did not answer within 10 seconds.",
                    behind: content.sample,
                    action: Button(
                      label: "Try again",
                      strength: ButtonStrength.solid,
                      onPressed: () => state.value = 0,
                    ),
                  ),
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
