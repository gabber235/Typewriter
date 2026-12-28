import "package:typewriter_panel/typewriter_panel.dart";

/// Fixed corner header aligned with the ruler height.
class TimelineTopLeftHeader extends StatelessWidget {
  const TimelineTopLeftHeader({
    required this.viewport,
    required this.style,
    super.key,
  });

  final TimelineViewport viewport;
  final TimelineStyle style;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      height: style.rulerHeight,
      padding: EdgeInsets.symmetric(horizontal: style.headerPadding),
      decoration: BoxDecoration(
        color: style.palette.headerBackground,
        border: Border(bottom: BorderSide(color: style.palette.headerDivider)),
      ),
      alignment: AlignmentDirectional.centerEnd,
      // What the numbers beside it count.
      child: Text(
        "Frames",
        style: textTheme.bodySmall?.copyWith(color: style.palette.textMuted),
      ),
    );
  }
}

/// Scrolls vertically with the plane while remaining fixed horizontally.
///
/// Headers consume the same [TimelineTrackGeometry] as the plane, so culling
/// and vertical alignment stay consistent with rendered elements.
class TimelineTrackHeaders extends StatelessWidget {
  const TimelineTrackHeaders({
    required this.placement,
    required this.viewport,
    required this.style,
    super.key,
  });

  final TimelinePlacementResult placement;
  final TimelineViewport viewport;
  final TimelineStyle style;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(color: style.palette.headerBackground),
        child: Stack(
          children: [
            for (final trackLayout in placement.tracks.where(
              (element) => element.isVisible(viewport),
            ))
              Positioned(
                top: trackLayout.top - viewport.verticalOffset,
                left: 0,
                right: 0,
                height: trackLayout.height,
                child: Container(
                  padding: EdgeInsets.all(style.headerPadding),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: style.palette.headerDivider),
                    ),
                  ),
                  child: trackLayout.track.header(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
