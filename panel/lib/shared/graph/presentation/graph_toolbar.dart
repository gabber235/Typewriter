import "package:typewriter_panel/typewriter_panel.dart";

/// The small bar in the corner of a canvas: how large it shows, and tidying it
/// up. Everything in it has a key as well.
///
/// The size in the middle also shows all of the graph, as on most canvases. On
/// a phone two fingers zoom, so only tidying up stays.
class GraphToolbar extends StatelessWidget {
  const GraphToolbar({
    required this.viewport,
    required this.onZoom,
    required this.onShowAll,
    required this.onTidyUp,
    required this.fits,
    required this.tidiesSelection,
    super.key,
  });

  final GraphViewportController viewport;

  /// Zooms by a factor around the middle.
  final ValueChanged<double> onZoom;
  final VoidCallback onShowAll;

  /// Null where nobody can move anything.
  final VoidCallback? onTidyUp;

  /// Whether tidying up only touches what is selected.
  final bool tidiesSelection;

  /// Whether the graph is at least as wide as [narrowest]. A narrower one has
  /// only the keys.
  final bool fits;

  static const narrowest = 280.0;

  /// The room it takes above the bottom of the graph.
  static const height = 52.0;

  static const _step = 1.25;

  @override
  Widget build(BuildContext context) {
    final phone = context.isMobile;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    if (phone && onTidyUp == null || !fits) return const SizedBox.shrink();
    Widget part({
      required String label,
      required Command command,
      required VoidCallback onPressed,
      required Widget child,
    }) => Pressable(
      label: label,
      tooltip: label,
      command: command,
      radius: 8,
      onPressed: onPressed,
      child: SizedBox(
        height: context.spacing.space8,
        child: Center(widthFactor: 1, child: child),
      ),
    );
    Widget icon(IconData icon) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: Icon(icon, size: 18),
    );

    return Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: context.shapes.largeBorderRadius,
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow.withValues(alpha: 0.12),
                offset: const Offset(0, 2),
                blurRadius: 8,
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(context.spacing.space1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                if (!phone) ...[
                  part(
                    label: "Zoom out",
                    command: BoardCommands.zoomOut,
                    onPressed: () => onZoom(1 / _step),
                    child: icon(Icons.remove_rounded),
                  ),
                  part(
                    label: "Show all",
                    command: BoardCommands.showAll,
                    onPressed: onShowAll,
                    child: SizedBox(
                      width: scaler.scale(44),
                      child: ListenableBuilder(
                        listenable: viewport.transformation,
                        builder: (context, _) => Text(
                          "${(viewport.scale * 100).round()}%",
                          textAlign: TextAlign.center,
                          textScaler: scaler,
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                  part(
                    label: "Zoom in",
                    command: BoardCommands.zoomIn,
                    onPressed: () => onZoom(_step),
                    child: icon(Icons.add_rounded),
                  ),
                ],
                if (onTidyUp case final tidy?)
                  part(
                    label: tidiesSelection
                        ? "Tidy up the selection"
                        : "Tidy up",
                    command: BoardCommands.tidyUp,
                    onPressed: tidy,
                    child: icon(Icons.auto_fix_high_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
