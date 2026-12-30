import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// How a join code tells the time it has left, from days down to the last
/// seconds, and that it has no end. "Next change" jumps to just before the badge
/// says it another way, and three seconds later you see it change.
@widgetbook.UseCase(
  name: "Time left",
  type: CountdownBadge,
  path: "Building blocks/Messages",
)
Widget countdownBadgeUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Ends()));

/// Just before the badge says it another way.
const _turns = [
  Duration(days: 1),
  Duration(hours: 1),
  Duration(minutes: 5),
  Duration(minutes: 1),
  Duration.zero,
];

class _Ends extends HookWidget {
  const _Ends();

  @override
  Widget build(BuildContext context) {
    final now = useMemoized(DateTime.now);
    final turn = useState(0);
    final code = useState((
      start: now.subtract(const Duration(days: 4)),
      end: now.add(const Duration(days: 3)),
    ));
    void next() {
      final left = _turns[turn.value++ % _turns.length];
      code.value = (
        start: code.value.start,
        end: DateTime.now().add(left + const Duration(milliseconds: 2900)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        CountdownBadge(start: now, end: null),
        for (final (left, whole) in const [
          (Duration(days: 6, hours: 4), Duration(days: 7)),
          (Duration(hours: 2, minutes: 59), Duration(hours: 12)),
          (Duration(minutes: 24), Duration(hours: 1)),
          (Duration(minutes: 4, seconds: 30), Duration(minutes: 15)),
          (Duration(seconds: 45), Duration(minutes: 2)),
          (Duration.zero, Duration(days: 1)),
        ])
          CountdownBadge(
            start: now.add(left - whole),
            end: now.add(left + const Duration(milliseconds: 500)),
          ),
        SizedBox(height: context.spacing.space3),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space4,
          children: [
            Button(label: "Next change", onPressed: next),
            SizedBox(
              width: 130,
              child: Align(
                alignment: Alignment.centerLeft,
                child: CountdownBadge(
                  start: code.value.start,
                  end: code.value.end,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
