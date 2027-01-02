import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// How a Host, Realm or Engine is doing, and who is connected or since when
/// they are gone. Pick a state below the large ones to see them change.
@widgetbook.UseCase(
  name: "Status and connection",
  type: StatusIndicator,
  path: "Building blocks/Messages",
)
Widget statusIndicatorUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 720,
      groups: [
        StoryGroup("How it is doing", [
          for (final state in _states) _Status(state),
          const _OnCard(),
        ]),
        StoryGroup("Going from one to another", [
          _Changing(
            states: [for (final (_, name) in _states) name],
            builder: (state) => _Status(_states[state]),
          ),
        ]),
        StoryGroup("Whether it is connected", [
          for (final absence in _absences) _Connection(absence),
        ]),
        StoryGroup("Going and coming back", [
          _Changing(
            states: [for (final (name, _, _) in _absences) name],
            builder: (state) => _Connection(_absences[state]),
          ),
        ]),
      ],
    ),
  ),
);

const _states = [
  (StatusTone.offline, "Offline"),
  (StatusTone.working, "Starting"),
  (StatusTone.active, "Active"),
  (StatusTone.warning, "Drifted"),
  (StatusTone.error, "Failed"),
];

/// What a person calls it, whether it is there, and how long it is gone.
const _absences = [
  ("Online", true, null),
  ("Just left", false, Duration(seconds: 20)),
  ("Gone for a while", false, Duration(minutes: 42)),
  ("Gone for days", false, Duration(days: 3)),
  ("Never connected", false, null),
];

class _Status extends StatelessWidget {
  const _Status(this.state, {this.ink});

  final (StatusTone, String) state;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final (tone, label) = state;
    return StatusIndicator(tone: tone, label: label, ink: ink);
  }
}

class _Connection extends StatelessWidget {
  const _Connection(this.absence);

  final (String, bool, Duration?) absence;

  @override
  Widget build(BuildContext context) {
    final (_, online, gone) = absence;
    return ConnectionIndicator(
      isOnline: online,
      lastSeen: gone == null ? null : DateTime.now().subtract(gone),
    );
  }
}

/// All of them on a card with a color of its own, which gives them one ink.
class _OnCard extends StatelessWidget {
  const _OnCard();

  @override
  Widget build(BuildContext context) {
    final card = context.colors.brand;
    return SurfaceContainer(
      duration: Duration.zero,
      decoration: BoxDecoration(
        color: card,
        borderRadius: context.shapes.largeBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space4),
        child: Wrap(
          spacing: context.spacing.space4,
          runSpacing: context.spacing.space2,
          children: [
            for (final state in _states) _Status(state, ink: card.on(context)),
          ],
        ),
      ),
    );
  }
}

class _Changing extends HookWidget {
  const _Changing({required this.states, required this.builder});

  final List<String> states;
  final Widget Function(int state) builder;

  @override
  Widget build(BuildContext context) {
    final state = useState(0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space5,
      children: [
        Transform.scale(
          scale: 2,
          alignment: Alignment.centerLeft,
          child: builder(state.value),
        ),
        Switchboard(
          states: states,
          state: state.value,
          onChanged: (next) => state.value = next,
        ),
      ],
    );
  }
}
