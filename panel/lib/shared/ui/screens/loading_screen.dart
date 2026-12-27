import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet: the shapes
/// of the panel, and the typewriter at work low in the window.
///
/// Anything smaller shows a [Shimmer] of itself instead.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({this.title = "Waiting for connection", super.key});

  /// What it waits for.
  final String title;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final figure = TypewriterCharacter.within(
        Size(place.maxWidth * 0.8, place.maxHeight * 0.5),
        most: 520,
      );
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Shimmer(
              label: "the panel",
              fades: true,
              child: PanelSample(),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _Rising(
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
                          ),
                        ),
                        TypedText(title, style: _textStyle(context)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  TextStyle _textStyle(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return (context.isMobile ? texts.titleLarge : texts.headlineMedium)!
        .copyWith(color: Surface.foregroundOf(context));
  }
}

/// Lets [child] come up from below the window.
class _Rising extends HookWidget {
  const _Rising({required this.child});

  final Widget child;

  /// Most of what loads is there before anyone can look, so it waits a moment.
  static const _patience = 0.18;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final risen = useAnimationController(
      duration: const Duration(milliseconds: 900),
      initialValue: still ? 1 : 0,
    );
    useEffect(() {
      still ? risen.value = 1 : unawaited(risen.forward());
      return null;
    }, [still]);
    return Slide(
      position: risen
          .drive(
            CurveTween(
              curve: const Interval(
                _patience,
                1,
                curve: Cubic(0.16, 1, 0.3, 1),
              ),
            ),
          )
          .drive(Tween(begin: const Offset(0, 1.1), end: Offset.zero)),
      child: child,
    );
  }
}
