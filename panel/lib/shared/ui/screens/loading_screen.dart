import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet.
///
/// Anything smaller shows a [Shimmer] of itself instead.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({this.title = "Waiting for connection", super.key});

  /// What it waits for.
  final String title;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const Shimmer(label: "the panel", fades: true, child: PanelSample()),
      Center(
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.all(context.spacing.space4),
          child: ClearPatch(
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: context.spacing.space4,
                children: [
                  // As large as on an [ErrorScreen], which may come next.
                  const SizedBox(
                    width: StandIn.figureWidth,
                    child: TypewriterCharacter(doing: TypewriterAct.loading),
                  ),
                  Semantics(
                    liveRegion: true,
                    label: title,
                    excludeSemantics: true,
                    child: ButtonLabel(
                      text: title,
                      rippling: true,
                      style: _textStyle(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  TextStyle _textStyle(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return (context.isMobile ? texts.titleLarge : texts.headlineSmall)!
        .copyWith(color: Surface.foregroundOf(context));
  }
}
