import "package:typewriter_panel/typewriter_panel.dart";

/// Stands in for the whole panel while nothing of it can show yet.
///
/// Anything smaller shows a [ShimmerBox] in its own shape instead.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({this.title = "Waiting for connection", super.key});

  /// What it waits for.
  final String title;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: ShimmerFill(child: ShimmerPanel())),
      Align(
        alignment: const Alignment(0, 0.8),
        child: StatusIndicator(tone: StatusTone.working, label: title),
      ),
    ],
  );
}
