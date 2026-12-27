import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet.
///
/// Anything smaller shows a [Shimmer] of itself instead.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({this.title = "Waiting for connection", super.key});

  /// What it waits for.
  final String title;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Expanded(
        flex: 3,
        child: Shimmer(label: "the panel", fades: true, child: PanelSample()),
      ),
      Expanded(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(context.spacing.space4),
            child: Semantics(
              liveRegion: true,
              label: title,
              excludeSemantics: true,
              child: ButtonLabel(
                text: title,
                rippling: true,
                style: Theme.of(context).textTheme.headlineMedium!
                    .copyWith(color: Surface.foregroundOf(context)),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
