import "package:typewriter_panel/typewriter_panel.dart";

/// Stands over the page while its connection is gone for a moment.
///
/// The page steps back, so a person sees that it can be read and not used. Who
/// presses it anyway gets a nudge from the card that says why. When the
/// connection [works] again the page is back at once, and the card tells it for
/// a moment without being in the way.
class ConnectionLost extends HookWidget {
  const ConnectionLost({required this.lost, required this.works, super.key});

  final bool lost;
  final bool works;

  /// How long the card tells that the connection is back.
  static const _tells = Duration(milliseconds: 1300);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final wasLost = usePrevious(lost) ?? false;
    final back = useState(false);
    useEffect(() {
      back.value = !lost && works && wasLost;
      return back.value ? Timer(_tells, () => back.value = false).cancel : null;
    }, [lost]);

    final far = useAnimationController(
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 180),
    );
    final arrival = useAnimationController(
      duration: const Duration(milliseconds: 420),
      reverseDuration: const Duration(milliseconds: 200),
    );
    final nudge = useAnimationController(
      duration: const Duration(milliseconds: 420),
    );
    final shown = lost || back.value;
    useEffect(() {
      unawaited(lost ? far.forward() : far.reverse());
      return null;
    }, [lost]);
    useEffect(() {
      unawaited(shown ? arrival.forward() : arrival.reverse());
      return null;
    }, [shown]);

    return AnimatedBuilder(
      animation: Listenable.merge([far, arrival, nudge]),
      builder: (context, card) {
        if (arrival.isDismissed && far.isDismissed) {
          return const SizedBox.shrink();
        }
        final along = Curves.easeOutCubic.transform(arrival.value);
        final lean = still
            ? 0.0
            : sin(nudge.value * pi * 4) * (1 - nudge.value) * 7;
        return IgnorePointer(
          ignoring: !lost,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => unawaited(nudge.forward(from: 0)),
            child: ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor
                  .withValues(alpha: 0.62 * far.value),
              child: Opacity(
                opacity: along,
                child: Transform.translate(
                  offset: Offset(lean, still ? 0 : (1 - along) * 18),
                  child: card,
                ),
              ),
            ),
          ),
        );
      },
      child: SafeArea(
        minimum: EdgeInsets.all(context.spacing.space4),
        child: Center(child: _Card(back: !lost)),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({required this.back});

  final bool back;

  static const _width = 320.0;
  static const _figure = 148.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unsaved = ref.watch(
      localWorkProvider.select((state) => state.blocksNavigation),
    );
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceEmphasized,
          borderRadius: context.shapes.largeBorderRadius,
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(
                alpha: context.isDarkMode ? 0.24 : 0.1,
              ),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: SizedBox(
          width: _width,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              context.spacing.space5,
              context.spacing.space2,
              context.spacing.space5,
              context.spacing.space5,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space2,
              children: [
                SizedBox(
                  height: _figure,
                  child: TypewriterCharacter(
                    doing: back
                        ? TypewriterAct.succeeded
                        : TypewriterAct.reconnecting,
                  ),
                ),
                TypedText.told(
                  back ? "Connected again" : "Connection lost",
                  style: texts.titleMedium?.copyWith(
                    color: colors.contentPrimary,
                  ),
                ),
                // The shorter words take the room of the longer ones.
                Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    for (final (shown, text) in [
                      (
                        !back,
                        "You can read on. Changing things works again as soon "
                            "as we are back."
                            "${unsaved ? " Your unsaved changes are safe."
                                      "" : ""}",
                      ),
                      (back, "You can go on where you were."),
                    ])
                      AnimatedOpacity(
                        opacity: shown ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: ExcludeSemantics(
                          excluding: !shown,
                          child: Text(
                            text,
                            textAlign: TextAlign.center,
                            style: texts.bodyMedium?.copyWith(
                              color: colors.contentSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
