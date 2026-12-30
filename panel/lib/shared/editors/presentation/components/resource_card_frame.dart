import "package:typewriter_panel/typewriter_panel.dart";

/// What a page adds to a card on it, whatever that draws: the shadow it lies
/// on, the ring that tells its state and the sign of a problem.
///
/// All of it follows the [outline] of the card.
class ResourceCardFrame extends StatelessWidget {
  const ResourceCardFrame({
    required this.outline,
    required this.severe,
    required this.child,
    this.ground,
    super.key,
  });

  final OutlinedBorder outline;

  /// Whether what is wrong with it stops it from working, or null when nothing
  /// is wrong.
  final bool? severe;

  /// What lies below [child], for a card that does not draw it itself.
  final Color? ground;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final interaction = PresentationInteractionScope.of(context);
    final colors = context.colors;
    final raised = interaction.hovered && !interaction.disabled;
    final ring = switch (interaction) {
      _ when interaction.dropRejected => colors.danger,
      _ when interaction.dropAccepted || interaction.selected =>
        colors.selection,
      _ when interaction.focused => colors.focusRing,
      _ when interaction.routed => colors.selection.withValues(alpha: 0.5),
      _ => null,
    };
    return _Signed(
      severe: severe,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        decoration: ShapeDecoration(
          color: ground,
          shape: outline,
          shadows: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: raised ? 0.16 : 0.08),
              blurRadius: raised ? 14 : 6,
              offset: Offset(0, raised ? 4 : 1.5),
            ),
          ],
        ),
        foregroundDecoration: ShapeDecoration(
          shape: outline.copyWith(
            side: BorderSide(
              color: ring ?? colors.selection.withValues(alpha: 0),
              width: 2.5,
              strokeAlign: BorderSide.strokeAlignOutside,
            ),
          ),
        ),
        child: child,
      ),
    );
  }
}

/// A card with a [ProblemSign] on its corner, or without one while [severe] is
/// null. It sticks out of the card, so it breaks the outline of the only ones
/// that need a look. The far away sketch has the same sign at the same place.
class _Signed extends StatelessWidget {
  const _Signed({required this.severe, required this.child});

  final bool? severe;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned(
        top: GraphSketch.markAt.dy - GraphSketch.markRadius,
        right: -GraphSketch.markAt.dx - GraphSketch.markRadius,
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, shown) =>
                ScaleTransition(scale: shown, child: child),
            child: switch (severe) {
              null => const SizedBox.square(
                dimension: GraphSketch.markRadius * 2,
              ),
              final severe => ProblemSign(
                key: ValueKey(severe),
                severe: severe,
                size: GraphSketch.markRadius * 2,
              ),
            },
          ),
        ),
      ),
    ],
  );
}
