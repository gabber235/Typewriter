import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// A place in all its states, with the shapes of what really stands there. It
/// keeps them while it loads, when it turns out empty and when it fails.
@widgetbook.UseCase(
  name: "Loading, empty and failed",
  type: StandIn,
  path: "Building blocks/Loading, empty and error",
)
Widget standInUseCase(BuildContext context) => Story(
  const [],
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
            states: const ["Loading", "Empty", "Failed"],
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
              child: switch (state.value) {
                0 => Shimmer(
                  label: content.label,
                  fades: true,
                  child: content.sample,
                ),
                1 => StandIn(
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
      ],
    );
  }
}
