import "package:typewriter_panel/typewriter_panel.dart";

/// Fixed corner header aligned with the ruler height, with the buttons that
/// size all tracks.
class TimelineTopLeftHeader extends StatelessWidget {
  const TimelineTopLeftHeader({
    required this.width,
    required this.sizing,
    required this.style,
    super.key,
  });

  final double width;
  final TimelineSizing sizing;
  final TimelineStyle style;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget button({
      required String label,
      required Command command,
      required IconData icon,
      required double by,
      required bool enabled,
    }) => Pressable(
      label: label,
      tooltip: label,
      command: command,
      radius: 8,
      color: style.palette.textMuted,
      onPressed: enabled ? () => sizing.all(by) : null,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: 18),
      ),
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Container(
      height: style.rulerHeight,
      padding: EdgeInsets.symmetric(horizontal: style.headerPadding / 2),
      decoration: BoxDecoration(
        color: style.palette.headerBackground,
        border: Border(bottom: BorderSide(color: style.palette.headerDivider)),
      ),
      child: Row(
        children: [
          button(
            label: "Lower tracks",
            command: BoardCommands.lowerTracks,
            icon: Icons.density_small_rounded,
            by: 1 / TimelineSizing.step,
            enabled: sizing.canShrink,
          ),
          button(
            label: "Taller tracks",
            command: BoardCommands.tallerTracks,
            icon: Icons.density_large_rounded,
            by: TimelineSizing.step,
            enabled: sizing.canGrow,
          ),
          // What the numbers beside it count.
          if (width > 92 + 60 * scale)
            Expanded(
              child: Text(
                "Frames",
                textAlign: TextAlign.end,
                maxLines: 1,
                style: textTheme.bodySmall?.copyWith(
                  color: style.palette.textMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Scrolls vertically with the plane while remaining fixed horizontally.
///
/// Headers consume the same [TimelineTrackGeometry] as the plane, so culling
/// and vertical alignment stay consistent with rendered elements. The edge below
/// a header makes its track taller or lower.
class TimelineTrackHeaders extends StatelessWidget {
  const TimelineTrackHeaders({
    required this.placement,
    required this.sizing,
    required this.viewport,
    required this.style,
    super.key,
  });

  final TimelinePlacementResult placement;
  final TimelineSizing sizing;
  final TimelineViewport viewport;
  final TimelineStyle style;

  /// The highest a card gets. A name needs no more, whatever stands beside it.
  static const _highest = 72.0;

  @override
  Widget build(BuildContext context) {
    final visible = [
      for (final track in placement.tracks)
        if (track.isVisible(viewport)) track,
    ];
    final highest = max(_highest, sizing.lanes.height);
    return ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(color: style.palette.headerBackground),
        child: Stack(
          children: [
            for (final trackLayout in visible)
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
                          top: trackLayout.rows.size.padding,
                          left: style.headerPadding,
                          right: style.headerPadding / 2,
                          height: min(trackLayout.rows.heightOf(0), highest),
                          child: Lands(
                            along: ArrivalRow(trackLayout.track.id),
                            // The plane begins right beside it.
                            room: style.headerPadding / 2,
                            taken: sizing.controller.inUse.contains(
                              trackLayout.track.id,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: context.shapes.mediumBorderRadius,
                            ),
                            child: trackLayout.track.header(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            for (final track in visible)
              if (sizing.layout.trackById[track.track.id] case final layout?
                  when !track.track.arrives)
                _edge(track, layout),
          ],
        ),
      ),
    );
  }

  Widget _edge(TimelineTrackGeometry track, TimelineTrackLayout layout) {
    final id = track.track.id;
    // It reaches into both rows as far as no card is there, or a little more.
    final thickness = clampDouble(track.rows.size.padding * 2, 8, 16);
    return Positioned(
      key: ValueKey(("height", id.id)),
      top: track.bottom - viewport.verticalOffset - thickness / 2,
      left: 0,
      right: 0,
      height: thickness,
      // The keys size the track a person is on, so it is no stop on the way.
      child: ExcludeFocus(
        child: _TrackEdge(sizing: sizing, track: layout, thickness: thickness),
      ),
    );
  }
}

class _TrackEdge extends HookWidget {
  const _TrackEdge({
    required this.sizing,
    required this.track,
    required this.thickness,
  });

  final TimelineSizing sizing;
  final TimelineTrackLayout track;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final held = useRef(false);
    return DragHandle(
      axis: Axis.vertical,
      semanticLabel: "Track height",
      hitThickness: thickness,
      normalSize: sizing.normalHeightOf(track),
      minSize: sizing.lowestOf(track),
      maxSize: sizing.highestOf(track),
      getSize: () => sizing.heightOf(track),
      onDragStart: () => held.value = true,
      onDragEnd: () => held.value = false,
      onSizeChange: (height) => held.value
          ? sizing.drag(track, height)
          : sizing.toHeight(track, height),
    );
  }
}
