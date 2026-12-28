import "package:typewriter_panel/typewriter_panel.dart";

/// Shows on an entry what it did for the player that is followed: whether it
/// ran, and under it what it came to. Without a [step] it is only [child].
class RunStepLayer extends StatelessWidget {
  const RunStepLayer({required this.step, required this.child, super.key});

  final RunStep? step;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      child,
      if (step case final step?) ...[
        PositionedDirectional(
          top: -8,
          end: -8,
          child: _StepMark(state: step.state),
        ),
        if (step.shown case final shown?)
          PositionedDirectional(
            top: 0,
            bottom: 0,
            start: 8,
            end: 0,
            child: IgnorePointer(
              child: Slide(
                position: const AlwaysStoppedAnimation(Offset(0, 1)),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: _Shown(text: shown, state: step.state),
                ),
              ),
            ),
          ),
      ],
    ],
  );
}

Color _colorOf(BuildContext context, RunStepState state) => switch (state) {
  RunStepState.done => context.colors.success,
  RunStepState.running => context.colors.info,
  RunStepState.failed => context.colors.danger,
};

class _StepMark extends HookWidget {
  const _StepMark({required this.state});

  final RunStepState state;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final beat = useAnimationController(
      duration: const Duration(milliseconds: 1400),
    );
    final running = state == RunStepState.running;
    useEffect(() {
      running && !still ? unawaited(beat.repeat()) : beat.reset();
      return null;
    }, [running, still]);
    final color = _colorOf(context, state);
    return Semantics(
      label: switch (state) {
        RunStepState.done => "Has run",
        RunStepState.running => "Runs now",
        RunStepState.failed => "Went wrong",
      },
      child: SizedBox.square(
        dimension: 20,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (running)
              FadeTransition(
                opacity: Tween(begin: 0.5, end: 0.0).animate(beat),
                child: ScaleTransition(
                  scale: Tween(begin: 0.8, end: 1.9).animate(
                    CurvedAnimation(parent: beat, curve: Curves.easeOut),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 18),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: SizedBox.square(
                dimension: 18,
                child: Icon(
                  switch (state) {
                    RunStepState.done => Icons.check_rounded,
                    RunStepState.running => Icons.play_arrow_rounded,
                    RunStepState.failed => Icons.priority_high_rounded,
                  },
                  color: context.colors.surface,
                  size: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Shown extends StatelessWidget {
  const _Shown({required this.text, required this.state});

  final String text;
  final RunStepState state;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Container(
          width: 3,
          height: 14,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            color: _colorOf(context, state),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              height: 1.3,
              color: context.colors.contentPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}
