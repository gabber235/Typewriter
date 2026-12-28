import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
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
  members("Members", "No members yet", "Share a join code to invite someone."),
  codes(
    "Join codes",
    "No active join codes",
    "Generate one above and share it with whoever should join.",
  ),
  requests(
    "Join requests",
    "No join requests",
    "Whoever asks to join shows up here.",
  ),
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
    members => const MembersSample(),
    codes => const JoinCodesSample(),
    requests => const JoinRequestsSample(),
    services => const ServicesSample(),
    page => const ResourceSample(),
  };

  /// What really loaded.
  Widget get loaded => switch (this) {
    members => const _Members(),
    _ => sample,
  };
}

class _Members extends HookWidget {
  const _Members();

  @override
  Widget build(BuildContext context) {
    final selectedIds = useState<Set<skir.RecordId>>({});
    final members = useMemoized(() => storyMembers(Generator(1), 12));
    return CustomScrollView(
      primary: false,
      slivers: [
        if (context.isDesktop)
          MembersTable(
            members: members,
            selectedIds: selectedIds,
            onRemoveSelection: () {},
          )
        else
          MembersTabletList(
            members: members,
            selectedIds: selectedIds,
            onRemoveSelection: () {},
          ),
      ],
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
