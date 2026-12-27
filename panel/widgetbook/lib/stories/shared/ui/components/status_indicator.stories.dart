import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Every way a Host, Realm or Engine can be doing, on the page and on a card
/// with a color of its own. Press the button to see one change.
@widgetbook.UseCase(
  name: "Status",
  type: StatusIndicator,
  path: "Building blocks/Messages",
)
Widget statusIndicatorUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Statuses()));

/// Who is connected, and since when the others are not.
@widgetbook.UseCase(
  name: "Connection",
  type: ConnectionIndicator,
  path: "Building blocks/Messages",
)
Widget connectionIndicatorUseCase(BuildContext context) {
  final now = DateTime.now();
  return Story(
    const [],
    at: PanelLocation.component(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const ConnectionIndicator(isOnline: true),
          for (final ago in const [
            Duration(seconds: 20),
            Duration(minutes: 42),
            Duration(days: 3),
          ])
            ConnectionIndicator(isOnline: false, lastSeen: now.subtract(ago)),
          const ConnectionIndicator(isOnline: false),
        ],
      ),
    ),
  );
}

const _states = [
  (StatusTone.offline, "Offline"),
  (StatusTone.working, "Starting"),
  (StatusTone.active, "Active"),
  (StatusTone.warning, "Drifted"),
  (StatusTone.error, "Failed"),
];

class _Statuses extends HookWidget {
  const _Statuses();

  @override
  Widget build(BuildContext context) {
    final step = useState(0);
    final (tone, label) = _states[step.value % _states.length];
    final card = context.colors.brand;
    Widget all({Color? ink}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        for (final (tone, label) in _states)
          StatusIndicator(tone: tone, label: label, ink: ink),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space6,
      children: [
        Wrap(
          spacing: context.spacing.space6,
          runSpacing: context.spacing.space4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.all(context.spacing.space4),
              child: all(),
            ),
            SurfaceContainer(
              duration: Duration.zero,
              decoration: BoxDecoration(
                color: card,
                borderRadius: context.shapes.largeBorderRadius,
              ),
              child: Padding(
                padding: EdgeInsets.all(context.spacing.space4),
                child: all(ink: card.on(context)),
              ),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space4,
          children: [
            Button(label: "Next state", onPressed: () => step.value++),
            SizedBox(
              width: 90,
              child: Align(
                alignment: Alignment.centerLeft,
                child: StatusIndicator(tone: tone, label: label),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
