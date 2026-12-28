import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet: the shapes
/// of the panel, and the typewriter at work low in the window.
///
/// Anything smaller shows a [Shimmer] of itself instead.
class LoadingScreen extends StatelessWidget
    implements WaitingCover, ArrivesInParts {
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
                        child: TypedText(title, style: _textStyle(context)),
                      ),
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

  TextStyle _textStyle(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return (context.isMobile ? texts.titleLarge : texts.headlineMedium)!
        .copyWith(color: Surface.foregroundOf(context));
  }
}
