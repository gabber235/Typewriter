import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Every way a Host, Realm or Engine can be doing, on the page and on a card
/// with a color of its own. Pick one below to see it change.
@widgetbook.UseCase(
  name: "Status",
  type: StatusIndicator,
  path: "Building blocks/Messages",
)
Widget statusIndicatorUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Statuses()));

/// Who is connected, and since when the others are not. Pick a state on top to
/// see it change, or let time pass while it is gone.
@widgetbook.UseCase(
  name: "Connection",
  type: ConnectionIndicator,
  path: "Building blocks/Messages",
)
Widget connectionIndicatorUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Connections()));

/// How long something is gone, or null while it is there.
const _absences = [
  ("Online", null),
  ("Just left", Duration(seconds: 20)),
  ("Gone for a while", Duration(minutes: 42)),
  ("Gone for days", Duration(days: 3)),
];

class _Connections extends HookWidget {
  const _Connections();

  @override
  Widget build(BuildContext context) {
    final state = useState(0);
    final passed = useState(Duration.zero);
    ConnectionIndicator indicator(
      int state, [
      Duration passed = Duration.zero,
    ]) => switch (state < _absences.length ? _absences[state].$2 : null) {
      final absence? => ConnectionIndicator(
        isOnline: false,
        lastSeen: DateTime.now().subtract(absence + passed),
      ),
      null => ConnectionIndicator(isOnline: state == 0),
    };
    final gone = state.value > 0 && state.value < _absences.length;
    Widget pass(String label, Duration time) => Button(
      label: label,
      size: ButtonSize.small,
      strength: ButtonStrength.plain,
      onPressed: gone ? () => passed.value += time : null,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Transform.scale(
          scale: 2,
          alignment: Alignment.centerLeft,
          child: indicator(state.value, passed.value),
        ),
        SizedBox(height: context.spacing.space6),
        Switchboard(
          states: [for (final (name, _) in _absences) name, "Never connected"],
          state: state.value,
          onChanged: (next) {
            state.value = next;
            passed.value = Duration.zero;
          },
          more: [
            pass("5 minutes later", const Duration(minutes: 5)),
            pass("A day later", const Duration(days: 1)),
          ],
        ),
        SizedBox(height: context.spacing.space8),
        for (var state = 0; state <= _absences.length; state++)
          Padding(
            padding: EdgeInsets.only(bottom: context.spacing.space3),
            child: indicator(state),
          ),
      ],
    );
  }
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
    final (tone, label) = _states[step.value];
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
        Transform.scale(
          scale: 2,
          child: StatusIndicator(tone: tone, label: label),
        ),
        Switchboard(
          states: [for (final (_, name) in _states) name],
          state: step.value,
          onChanged: (next) => step.value = next,
        ),
      ],
    );
  }
}
