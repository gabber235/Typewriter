import "package:typewriter_panel/typewriter_panel.dart";

/// Presents the actions derived by a bound editing owner.
final class ApplyControls extends HookWidget {
  const ApplyControls({required this.control, super.key});
  final EditControl control;
  @override
  Widget build(BuildContext context) {
    useListenable(control);
    final state = control.state;
    if (!state.showControls) return const SizedBox.shrink();
    final waiting = state.hasSubmittedWork;
    final quiet = context.theme.textTheme.bodySmall?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    return Padding(
      // It belongs to what it saves, and never touches it.
      padding: EdgeInsets.only(top: context.spacing.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          for (final diagnostic in state.diagnostics)
            TextWithCode(
              diagnostic.message,
              style: quiet?.copyWith(color: context.colors.contentDanger),
            ),
          OverflowBar(
            alignment: state.status == null
                ? MainAxisAlignment.end
                : MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: context.spacing.space3,
            overflowSpacing: context.spacing.space2,
            children: [
              if (state.status case final status?)
                Semantics(liveRegion: true, child: Text(status, style: quiet)),
              Wrap(
                spacing: context.spacing.space2,
                runSpacing: context.spacing.space2,
                children: [
                  if (state.canDiscard)
                    Button(
                      label: state.hasLaterEdits
                          ? "Discard later edits"
                          : "Discard",
                      size: ButtonSize.small,
                      strength: ButtonStrength.plain,
                      onPressed: control.discard,
                    ),
                  if (state.canRetry)
                    Button(
                      label: "Try again",
                      size: ButtonSize.small,
                      onPressed: control.retry,
                    ),
                  if (waiting)
                    Button(
                      label: "Check again",
                      size: ButtonSize.small,
                      onPressed: control.refresh,
                    ),
                  // What is on its way cannot be sent once more.
                  if (!waiting || state.canApply)
                    Button(
                      label: "Apply",
                      size: ButtonSize.small,
                      strength: ButtonStrength.solid,
                      onPressed: state.canApply ? control.apply : null,
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
