import "package:typewriter_panel/typewriter_panel.dart";

/// Shared geometry, zoom limits, grid policy, and colors for one timeline.
///
/// Keep this value consistent across layout, placement, ruler, and render
/// layers. [fallback] derives a complete palette and scale from the active
/// Flutter theme.
@immutable
class TimelineStyle {
  const TimelineStyle({
    required this.rulerHeight,
    required this.trackPadding,
    required this.laneHeight,
    required this.laneGap,
    required this.nestedInset,
    required this.headerPadding,
    required this.minHeaderWidth,
    required this.maxHeaderWidth,
    required this.minPixelsPerFrame,
    required this.maxPixelsPerFrame,
    required this.gridMinorMinSpacing,
    required this.gridMajorMinSpacing,
    required this.gridTickSteps,
    required this.trailingFrames,
    required this.minSegmentWidth,
    required this.keyframeWidth,
    required this.keyframeSize,
    required this.edgeHandleWidth,
    required this.palette,
  }) : assert(gridTickSteps.length > 0);

  factory TimelineStyle.fallback(ThemeData theme) {
    final scheme = theme.colorScheme;
    final divider = scheme.outlineVariant;
    return TimelineStyle(
      rulerHeight: 56,
      trackPadding: 10,
      laneHeight: 52,
      laneGap: 8,
      nestedInset: 6,
      headerPadding: 12,
      minHeaderWidth: 100,
      maxHeaderWidth: 420,
      minPixelsPerFrame: 0.01,
      maxPixelsPerFrame: 56,
      gridMinorMinSpacing: 10,
      gridMajorMinSpacing: 50,
      gridTickSteps: const [
        1, 5, 10, 20, 100, 200, 1000, 2000, 10000, 20000, //
      ],
      trailingFrames: 40,
      minSegmentWidth: 24,
      keyframeWidth: 28,
      keyframeSize: 12,
      edgeHandleWidth: 10,
      palette: TimelinePalette(
        headerBackground: scheme.surfaceContainer,
        rulerBackground: scheme.surfaceContainer,
        trackBackground: scheme.surfaceContainerLowest,
        trackAltBackground: scheme.surfaceContainerLow,
        gridMinor: divider.withValues(alpha: 0.3),
        gridMajor: divider.withValues(alpha: 0.75),
        headerDivider: divider,
        textMuted: scheme.onSurfaceVariant,
      ),
    );
  }

  /// The frames between two lines that are at least [spacing] pixels apart.
  int tickStep(double pixelsPerFrame, double spacing) =>
      gridTickSteps.firstWhereOrNull(
        (step) => step * pixelsPerFrame >= spacing,
      ) ??
      gridTickSteps.last;

  /// The lines at this zoom.
  TimelineGrid gridAt(double pixelsPerFrame) => TimelineGrid(
    steps: gridTickSteps,
    pixelsPerFrame: pixelsPerFrame,
    smallSpacing: gridMinorMinSpacing,
    largeSpacing: gridMajorMinSpacing,
  );

  /// The height of a track with [laneCount] lanes.
  double trackHeight(int laneCount) =>
      trackPadding * 2 + lanesHeight(laneCount);

  double lanesHeight(num laneCount) =>
      laneCount * laneHeight + max(0, laneCount - 1) * laneGap;

  /// The height of the timeline ruler area at the top.
  final double rulerHeight;

  /// Vertical padding above and below each track's lanes.
  final double trackPadding;

  /// The height of each lane (row) in the timeline.
  final double laneHeight;

  /// The vertical gap between lanes.
  final double laneGap;

  /// How much closer to its owner something in a segment is than two lanes are,
  /// which leaves ground of the owner below it.
  final double nestedInset;

  /// The padding inside the header area.
  final double headerPadding;

  /// The minimum width of lane headers.
  final double minHeaderWidth;

  /// The maximum width of lane headers.
  final double maxHeaderWidth;

  /// The minimum number of pixels per frame for zooming out.
  final double minPixelsPerFrame;

  /// The maximum number of pixels per frame for zooming in.
  final double maxPixelsPerFrame;

  /// The pixels between small lines from which they come in.
  final double gridMinorMinSpacing;

  /// The pixels between lines from which they grow into large ones.
  final double gridMajorMinSpacing;

  /// The frames between two lines, for every zoom. Each divides the next.
  final List<int> gridTickSteps;

  /// Empty frame extent appended after the last element for navigation.
  final int trailingFrames;

  /// The minimum visual width assigned to a segment, even at low zoom.
  final double minSegmentWidth;

  /// Placement width reserved for a keyframe and its hit region.
  final double keyframeWidth;

  /// Visual size of the rotated keyframe marker inside its placement.
  final double keyframeSize;

  /// The width of edge handles for resizing segments.
  final double edgeHandleWidth;

  /// The color palette used for rendering timeline elements.
  final TimelinePalette palette;
}

@immutable
class TimelinePalette {
  const TimelinePalette({
    required this.headerBackground,
    required this.rulerBackground,
    required this.trackBackground,
    required this.trackAltBackground,
    required this.gridMinor,
    required this.gridMajor,
    required this.headerDivider,
    required this.textMuted,
  });

  /// The background color for lane headers.
  final Color headerBackground;

  /// The background color for the ruler area.
  final Color rulerBackground;

  /// The background color for standard tracks.
  final Color trackBackground;

  /// The background color for alternating tracks.
  final Color trackAltBackground;

  /// The color of a small line.
  final Color gridMinor;

  /// The color of a large line.
  final Color gridMajor;

  /// The color for dividers between headers and content.
  final Color headerDivider;

  /// The color for secondary/muted text.
  final Color textMuted;

  /// The color of [tick], somewhere between a small and a large line.
  Color lineOf(TimelineTick tick) {
    final color = Color.lerp(gridMinor, gridMajor, tick.large)!;
    return color.withValues(alpha: color.a * tick.shown);
  }
}
