import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet: the shapes
/// of the panel, and the typewriter at work low in the window.
///
/// Anything smaller shows a [Shimmer] of itself instead.
class LoadingScreen extends HookWidget
    implements WaitingCover, ArrivesInParts, CoversWithOtherShapes {
  const LoadingScreen({super.key});

  /// The same words for every step of getting there. Which of them takes long
  /// is nothing a person can do something with.
  static const _title = "Connecting to Typewriter";

  @override
  Widget build(BuildContext context) {
    final waited = useMemoized(() => LoadingDelay.waited(context));
    return LayoutBuilder(
      builder: (context, place) {
        final figure = TypewriterCharacter.within(
          Size(place.maxWidth * 0.8, place.maxHeight * 0.5),
          most: 520,
        );
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const CoverShapes(
                child: Shimmer(
                  label: "the panel",
                  fades: true,
                  child: PanelSample(),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: place.maxHeight * 0.09),
                  child: ClearPatch(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: context.spacing.space4,
                      children: [
                        SizedBox.fromSize(
                          size: figure,
                          child: const TypewriterCharacter(
                            doing: TypewriterAct.loading,
                            // Any further and it would come through the words below it.
                            comesFrom: Offset(0, 0.03),
                          ),
                        ),
                        Arriving(
                          order: 1,
                          after: waited,
                          child: TypedText(
                            _title,
                            after: waited,
                            style: _textStyle(context),
                          ),
                        ),
                        _LongerThanUsual(after: waited),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  TextStyle _textStyle(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return (context.isMobile ? texts.titleLarge : texts.headlineMedium)!
        .copyWith(color: Surface.foregroundOf(context));
  }
}

/// Admits after a while that this wait is a long one. Its place is there from
/// the start, so nothing moves for it.
class _LongerThanUsual extends HookWidget {
  const _LongerThanUsual({required this.after});

  /// How long a person waited before this was there.
  final Duration after;

  static const _usual = Duration(seconds: 4);

  @override
  Widget build(BuildContext context) {
    final late = useOverdue(waiting: true, patience: _usual - after);
    final long = late || after >= _usual;
    return AnimatedOpacity(
      opacity: long ? 1 : 0,
      duration: const Duration(milliseconds: 400),
      child: Semantics(
        liveRegion: true,
        child: ExcludeSemantics(
          excluding: !long,
          child: Text(
            "This takes longer than usual",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Surface.secondaryForegroundOf(context)),
          ),
        ),
      ),
    );
  }
}
