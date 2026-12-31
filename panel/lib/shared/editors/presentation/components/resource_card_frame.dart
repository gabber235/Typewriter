import "package:typewriter_panel/typewriter_panel.dart";

/// What a page adds to a card on it, whatever that draws: the shadow it lies
/// on, the ring that tells its state, the light under the pointer, the sign of
/// a problem, and the words over it that tell what the card has no room for.
///
/// All of it follows the [outline] of the card.
class ResourceCardFrame extends HookWidget {
  const ResourceCardFrame({
    required this.outline,
    required this.ink,
    required this.child,
    this.problems = const [],
    super.key,
  });

  final OutlinedBorder outline;

  /// The color of the words on it, which is also that of the light.
  final Color ink;

  /// What is wrong with it.
  final List<PortablePresentationDiagnostic> problems;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final interaction = PresentationInteractionScope.of(context);
    final colors = context.colors;
    final active = !interaction.disabled;
    final raised = interaction.hovered && active;
    final ring = switch (interaction) {
      _ when interaction.dropRejected => colors.danger,
      _ when interaction.dropAccepted || interaction.selected =>
        colors.selection,
      _ when interaction.focused => colors.focusRing,
      _ when interaction.routed => colors.selection.withValues(alpha: 0.5),
      _ => null,
    };
    final light = usePointerLight(active: active);
    final (tip, cutName) = _useCardTip();
    final content = useMemoized(GlobalKey.new);
    final card = KeyedSubtree(
      key: content,
      child: light.follow(
        ListenableBuilder(
          listenable: light,
          builder: (context, child) => CustomPaint(
            foregroundPainter: _LightPainter(
              outline: outline,
              pointer: light.at,
              color: ink.withValues(alpha: 0.2 * light.strength),
            ),
            child: child,
          ),
          child: CardTip(tell: tip, child: child),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        TweenAnimationBuilder<Decoration>(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          tween: DecorationTween(
            end: ShapeDecoration(
              // The card covers the inner half of the ring, so no line of the
              // page shows between the two.
              shape: outline.copyWith(
                side: BorderSide(
                  color: ring ?? colors.selection.withValues(alpha: 0),
                  width: 5,
                  strokeAlign: BorderSide.strokeAlignCenter,
                ),
              ),
              shadows: [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: raised ? 0.16 : 0.08),
                  blurRadius: raised ? 14 : 6,
                  offset: Offset(0, raised ? 4 : 1.5),
                ),
              ],
            ),
          ),
          builder: (context, decoration, child) =>
              DecoratedBox(decoration: decoration, child: child),
          child: problems.isEmpty && cutName == null
              ? card
              : ProblemTip(problems: problems, title: cutName, child: card),
        ),
        Positioned(
          top: GraphSketch.markAt.dy - GraphSketch.markRadius,
          right: -GraphSketch.markAt.dx - GraphSketch.markRadius,
          width: GraphSketch.markRadius * 2,
          height: GraphSketch.markRadius * 2,
          child: _Sign(severe: problems.isEmpty ? null : problems.areSevere),
        ),
      ],
    );
  }
}

/// Lets a name on a card tell the card what it had to cut, so a person can read
/// it by pointing anywhere at the card.
class CardTip extends InheritedWidget {
  const CardTip({required this.tell, required super.child, super.key});

  /// Says the whole name [teller] could not show, or null once it can.
  final void Function(Object teller, String? name) tell;

  static CardTip? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType();

  @override
  bool updateShouldNotify(CardTip old) => tell != old.tell;
}

/// What a name on a card told last, and where it tells it. Names find out while
/// they are laid out, so the card hears it right after that frame.
(void Function(Object, String?), String?) _useCardTip() {
  final context = useContext();
  final told = useState<(Object, String)?>(null);
  final tell = useCallback<void Function(Object, String?)>((teller, name) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (name != null) {
        told.value = (teller, name);
      } else if (told.value?.$1 == teller) {
        told.value = null;
      }
    });
  }, const []);
  return (tell, told.value?.$2);
}

/// The [ProblemSign] on the corner of a card, or nothing while [severe] is
/// null. It sticks out of the card, so it breaks the outline of the only ones
/// that need a look. The far away sketch has the same sign at the same place.
class _Sign extends HookWidget {
  const _Sign({required this.severe});

  final bool? severe;

  @override
  Widget build(BuildContext context) {
    final last = useRef(severe);
    if (severe != null) last.value = severe;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: severe == null ? 0 : 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: severe == null ? Curves.easeIn : Curves.easeOutBack,
      builder: (context, shown, _) => shown <= 0 || last.value == null
          ? const SizedBox.shrink()
          : IgnorePointer(
              child: Transform.scale(
                scale: shown,
                child: ProblemSign(
                  severe: last.value!,
                  size: GraphSketch.markRadius * 2,
                ),
              ),
            ),
    );
  }
}

final class _LightPainter extends CustomPainter {
  const _LightPainter({
    required this.outline,
    required this.pointer,
    required this.color,
  });

  final OutlinedBorder outline;
  final Offset pointer;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a <= 0) return;
    canvas
      ..save()
      ..clipPath(outline.getOuterPath(Offset.zero & size));
    paintShine(canvas, size, pointer: pointer, color: color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.pointer != pointer || old.color != color || old.outline != outline;
}
