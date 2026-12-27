import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// How long things take, typed the way people write it.
///
/// Type "36h", "1.5 days" or "90 minutes": the field says in full what it
/// understood. While typing, the arrows up and down change the part at the
/// cursor. Standing on the first field, the number keys take a suggestion.
@widgetbook.UseCase(
  name: "Duration",
  type: DurationField,
  path: "Building blocks/Color and date",
)
Widget durationFieldUseCase(BuildContext context) => const Story(
  [],
  at: PanelLocation.component(SizedBox(width: 480, child: _QuestTimes())),
);

class _QuestTimes extends HookWidget {
  const _QuestTimes();

  @override
  Widget build(BuildContext context) {
    final expires = useState<Duration?>(const Duration(days: 7));
    final wait = useState<Duration?>(const Duration(minutes: 1, seconds: 30));
    final pause = useState<Duration?>(null);
    final differing = pause.value == null;
    Widget titled(String title, Widget field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        ExcludeSemantics(child: SectionTitle(title: title)),
        field,
      ],
    );
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space6,
        children: [
          titled(
            "Quest expires after",
            DurationField(
              semanticLabel: "Quest expires after",
              value: expires.value,
              format: const DurationFormat(minimum: Duration(hours: 1)),
              suggestions: const [
                Duration(hours: 1),
                Duration(days: 1),
                Duration(days: 7),
                Duration(days: 30),
              ],
              onChanged: (value) => expires.value = value,
            ),
          ),
          titled(
            "Wait before the next line",
            DurationField(
              semanticLabel: "Wait before the next line",
              value: wait.value,
              format: const DurationFormat(maximum: Duration(minutes: 10)),
              look: const FieldLook(help: "At most 10 minutes"),
              onChanged: (value) => wait.value = value,
              onCleared: () => wait.value = null,
            ),
          ),
          titled(
            "Pause of three guards",
            DurationField(
              semanticLabel: "Pause of three guards",
              value: pause.value,
              mixed: differing,
              look: FieldLook(
                card: differing
                    ? const DifferingValues([
                        (owner: "Gate guard", value: "30s"),
                        (owner: "Harbor guard", value: "2m"),
                        (owner: "Night guard", value: "2m"),
                      ])
                    : null,
              ),
              onChanged: (value) => pause.value = value,
            ),
          ),
          titled(
            "Time since the quest started",
            const DurationField(
              semanticLabel: "Time since the quest started",
              value: Duration(hours: 3, minutes: 12),
              readOnly: true,
              onChanged: _never,
            ),
          ),
        ],
      ),
    );
  }

  static void _never(Duration value) {}
}
