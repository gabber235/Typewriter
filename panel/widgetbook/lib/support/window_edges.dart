import "package:typewriter_panel/typewriter_panel.dart";

/// Fills the window with [child] in the middle and something at every edge and
/// corner, for what has to find a place beside them.
class WindowEdges extends StatelessWidget {
  const WindowEdges({required this.edge, required this.child, super.key});

  /// Builds what stands at the edge of that name.
  final Widget Function(String name) edge;
  final Widget child;

  static const _edges = {
    "Top left": Alignment.topLeft,
    "Top": Alignment.topCenter,
    "Top right": Alignment.topRight,
    "Left": Alignment.centerLeft,
    "Right": Alignment.centerRight,
    "Bottom left": Alignment.bottomLeft,
    "Bottom": Alignment.bottomCenter,
    "Bottom right": Alignment.bottomRight,
  };

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Stack(
        children: [
          Center(child: SingleChildScrollView(child: child)),
          for (final MapEntry(key: name, value: place) in _edges.entries)
            Align(alignment: place, child: edge(name)),
        ],
      ),
    ),
  );
}
