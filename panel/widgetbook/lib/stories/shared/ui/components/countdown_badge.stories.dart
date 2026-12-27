import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// How a join code tells the time it has left, from days down to the last
/// seconds, and that it has no end. Two of them run out while you watch.
@widgetbook.UseCase(
  name: "Time left",
  type: CountdownBadge,
  path: "Building blocks/Messages",
)
Widget countdownBadgeUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Ends()));

class _Ends extends HookWidget {
  const _Ends();

  @override
  Widget build(BuildContext context) {
    final now = useMemoized(DateTime.now);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        const CountdownBadge(endDate: null),
        for (final left in const [
          Duration(days: 6, hours: 4),
          Duration(hours: 2, minutes: 59),
          Duration(minutes: 24),
          Duration(minutes: 1, seconds: 10),
          Duration(seconds: 20),
          Duration.zero,
        ])
          CountdownBadge(
            endDate: now.add(left + const Duration(milliseconds: 500)),
          ),
      ],
    );
  }
}
