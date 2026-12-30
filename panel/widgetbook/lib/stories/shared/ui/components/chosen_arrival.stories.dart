import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What stands beside a list, coming in for every choice. Choose slowly, and
/// then as quickly as you can: each one can be read at once.
@widgetbook.UseCase(
  name: "Beside a list",
  type: ChosenArrival,
  path: "Building blocks/Motion",
)
Widget chosenArrivalUseCase(BuildContext context) {
  final reduced = context.knobs.boolean(label: "Reduce motion");
  const story = ChosenArrivalStory();
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 760,
        height: 420,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: story,
          ),
        ),
      ),
    ),
  );
}

const _pages = [
  (
    "Arrival",
    "The player steps off the boat at dusk.",
    ["Show the title", "Play the harbor bells", "Wait for the first step"],
  ),
  (
    "Market",
    "Three traders call out, and one of them knows the way.",
    ["Greet the player", "Offer the map", "Take 12 coins", "Open the gate"],
  ),
  (
    "The old well",
    "Something answers from below.",
    ["Drop a stone", "Listen", "Climb down"],
  ),
  (
    "Finale",
    "The village remembers its name.",
    ["Light the lanterns", "Gather everyone", "Roll the credits"],
  ),
];

class ChosenArrivalStory extends HookWidget {
  const ChosenArrivalStory({super.key});

  @override
  Widget build(BuildContext context) {
    final chosen = useState(0);
    final (name, text, steps) = _pages[chosen.value];
    final texts = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 220,
          child: GlidingSelection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (name, _, _)) in _pages.indexed)
                  NavigationRow(
                    icon: const Icon(Icons.description_rounded),
                    label: name,
                    selected: index == chosen.value,
                    onPressed: () => chosen.value = index,
                  ),
              ],
            ),
          ),
        ),
        SizedBox(width: context.spacing.space6),
        Expanded(
          child: ChosenArrival(
            chosen: chosen.value,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space3,
              children: [
                Text(name, style: texts.headlineSmall),
                Text(text, style: texts.bodyMedium),
                for (final step in steps)
                  Well(
                    reacts: false,
                    child: Padding(
                      padding: EdgeInsets.all(context.spacing.space3),
                      child: Text(step, style: texts.bodyMedium),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
