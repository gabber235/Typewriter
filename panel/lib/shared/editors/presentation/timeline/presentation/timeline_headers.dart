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
                key: ValueKey(trackLayout.track.id),
                top: trackLayout.top - viewport.verticalOffset,
                left: 0,
                right: 0,
                height: trackLayout.height,
                // Its card stands beside the first lane, so the row can grow
                // below it while it stays where it is.
                child: ClipRect(
                  // Nothing is cut off a card that stands still.
                  clipBehavior: trackLayout.shown < 1
                      ? Clip.hardEdge
                      : Clip.none,
                  child: Opacity(
                    opacity: trackLayout.shown,
                    child: Stack(
                      children: [
                        Positioned(
                          top: style.trackPadding,
                          left: style.headerPadding,
                          right: style.headerPadding / 2,
                          height: style.laneHeight,
                          child: trackLayout.track.header(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
