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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space2,
      children: [
        if (state.status != null)
          Semantics(
            liveRegion: true,
            child: Text(
              state.status!,
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: Surface.secondaryForegroundOf(context),
              ),
            ),
          ),
        for (final diagnostic in state.diagnostics)
          TextWithCode(
            diagnostic.message,
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: context.colors.contentDanger,
            ),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          runSpacing: context.spacing.space2,
          spacing: context.spacing.space2,
          children: [
            if (state.canDiscard)
              Button(
                label: state.hasLaterEdits ? "Discard later edits" : "Discard",
                strength: ButtonStrength.plain,
                onPressed: control.discard,
              ),
            if (state.canRetry)
              Button(
                label: "Try again",
                strength: ButtonStrength.plain,
                onPressed: control.retry,
              ),
            if (state.hasSubmittedWork)
              Button(
                label: "Check again",
                strength: ButtonStrength.plain,
                onPressed: control.refresh,
              ),
            Button(
              label: "Apply",
              strength: ButtonStrength.solid,
              onPressed: state.canApply ? control.apply : null,
            ),
          ],
        ),
      ],
    );
  }
}
