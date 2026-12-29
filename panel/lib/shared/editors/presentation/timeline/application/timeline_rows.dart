import "package:typewriter_panel/typewriter_panel.dart";

/// The measures of one row at one size.
@immutable
class TimelineRowSize {
  const TimelineRowSize({
    required this.lane,
    required this.nested,
    required this.gap,
    required this.padding,
  });

  /// The height of a lane.
  final double lane;

  /// The height of a lane that only has what is in another segment.
  final double nested;

  /// The room between two lanes.
  final double gap;

  /// The room above the first lane and below the last.
  final double padding;

  /// How much closer to its owner something in a segment is than two lanes are,
  /// which leaves ground of the owner below it.
  double get inset => gap * 0.75;

  @override
  bool operator ==(Object other) =>
      other is TimelineRowSize &&
      other.lane == lane &&
      other.nested == nested &&
      other.gap == gap &&
      other.padding == padding;

  @override
  int get hashCode => Object.hash(lane, nested, gap, padding);
}

/// The measures of a row at every size a person can give it.
///
/// Lower than normal the room around a lane goes first, together with the
/// height of what is in another segment. That ends as a mark, which still tells
/// when it happens. A lane never gets lower than its name needs.
@immutable
class TimelineLanes {
  const TimelineLanes({
    required this.height,
    required this.gap,
    required this.padding,
    this.textScale = 1,
  });

  /// The normal height of a lane.
  final double height;
  final double gap;
  final double padding;

  /// How much larger than usual a person reads.
  final double textScale;

  static const _mark = 6.0;
  static const _lowGap = 2.0;
  static const _lowPadding = 3.0;

  double get lowest => min(height, nameSize * lineHeight * textScale + 6);
  double get highest => max(height, 260 * textScale);

  /// The smallest size a name is written in, and how high its line is.
  static const nameSize = 12.0;
  static const lineHeight = 1.2;

  TimelineLanes forText(TextScaler scaler) => TimelineLanes(
    height: height,
    gap: gap,
    padding: padding,
    textScale: max(1, scaler.scale(nameSize) / nameSize),
  );

  double get lowestScale => lowest / height;
  double get highestScale => highest / height;

  /// The measures at [scale] times the normal height.
  TimelineRowSize at(double scale) {
    final lane = clampDouble(height * scale, lowest, highest);
    final room = height - lowest;
    final normal = room == 0 ? 1.0 : min(1.0, (lane - lowest) / room);
    double between(double low, double high, double at) =>
        low >= high ? high : low + (high - low) * at;
    return TimelineRowSize(
      lane: lane,
      nested: between(min(_mark, lane), lane, normal),
      gap: between(_lowGap, gap, normal),
      padding: between(_lowPadding, padding, normal),
    );
  }

  /// The scale at which [track] is [height] pixels high.
  double scaleFor(TimelineTrackLayout track, double height) {
    var low = lowestScale;
    var high = highestScale;
    for (var step = 0; step < 24; step++) {
      final middle = (low + high) / 2;
      TimelineRows.of(track, at(middle)).height < height
          ? low = middle
          : high = middle;
    }
    return (low + high) / 2;
  }
}

/// How high a person wants the tracks: [all] of them, and some more or less
/// than the others. One is the normal height.
@immutable
class TimelineHeights {
  const TimelineHeights({this.all = 1, this.own = const {}});

  final double all;
  final Map<TimelineIdentifier, double> own;

  double of(TimelineIdentifier track) => all * (own[track] ?? 1);

  bool get areNormal => all == 1 && own.isEmpty;

  TimelineHeights withAll(double all) => TimelineHeights(all: all, own: own);

  /// These with [track] at [scale] times the others, or like them for null.
  TimelineHeights withOwn(TimelineIdentifier track, double? scale) =>
      TimelineHeights(
        all: all,
        own: {
          for (final MapEntry(:key, :value) in own.entries)
            if (key != track) key: value,
          if (scale != null && (scale - 1).abs() > 0.004) track: scale,
        },
      );
}

/// Tells the measures of the row of a track.
typedef TimelineSizeOf = TimelineRowSize Function(TimelineIdentifier track);

/// Where the lanes of one track are, counted from its top.
@immutable
class TimelineRows {
  const TimelineRows(this.heights, this.size);

  /// The lanes of [track], where one that only has what is in another segment
  /// can be lower.
  factory TimelineRows.of(TimelineTrackLayout track, TimelineRowSize size) {
    final nested = size.nested == size.lane ? const <int>{} : track.nestedLanes;
    return TimelineRows([
      for (var lane = 0; lane < max(1, track.laneCount); lane++)
        if (nested.contains(lane)) size.nested else size.lane,
    ], size);
  }

  final List<double> heights;
  final TimelineRowSize size;

  double get height =>
      size.padding * 2 + heights.sum + max(0, heights.length - 1) * size.gap;

  double _of(int lane) => heights.elementAtOrNull(lane) ?? size.lane;

  /// The top of [lane], which can be somewhere between two.
  double at(double lane) {
    if (lane < 0) return size.padding + lane * (size.lane + size.gap);
    final whole = lane.floor();
    var top = size.padding;
    for (var before = 0; before < whole; before++) {
      top += _of(before) + size.gap;
    }
    return top + (lane - whole) * (_of(whole) + size.gap);
  }

  /// The height of [count] lanes from [lane] on.
  double heightOf(double lane, [double count = 1]) =>
      max(0, at(lane + count) - at(lane) - size.gap);

  /// The lane whose top is at [y].
  double laneAt(double y) {
    var from = size.padding;
    if (y < from) return (y - from) / (size.lane + size.gap);
    for (var lane = 0; ; lane++) {
      final extent = _of(lane) + size.gap;
      if (extent <= 0) return lane.toDouble();
      if (y < from + extent) return lane + (y - from) / extent;
      from += extent;
    }
  }

  /// Where something starts or ends, from the top to the bottom.
  Iterable<double> get edges sync* {
    yield 0;
    var top = size.padding;
    for (final height in heights) {
      yield top;
      yield top += height;
      top += size.gap;
    }
    yield height;
  }
}

/// The tracks of a layout below each other.
class TimelineStack {
  TimelineStack(this.layout, TimelineSizeOf sizeOf) {
    var top = 0.0;
    for (final track in layout.tracks) {
      final rows = TimelineRows.of(track, sizeOf(track.track.id));
      _places[track.track.id] = (top, rows.height);
      _edges.addAll(rows.edges.map((edge) => top + edge));
      top += rows.height;
    }
    height = top;
  }

  final TimelineLayoutResult layout;
  late final double height;
  final _places = <TimelineIdentifier, (double, double)>{};
  final _edges = <double>[];

  double? topOf(TimelineIdentifier track) => _places[track]?.$1;
  double? heightOf(TimelineIdentifier track) => _places[track]?.$2;

  /// The place at [y] in a measure that every size of the same tracks shares.
  double placeAt(double y) {
    if (_edges.isEmpty || y <= 0) return y;
    if (y >= height) return _edges.length - 1 + y - height;
    final next = lowerBound(_edges, y);
    if (next == 0) return 0;
    final from = _edges[next - 1];
    final extent = _edges[next] - from;
    return extent == 0 ? next.toDouble() : next - 1 + (y - from) / extent;
  }

  /// Where [place] is among these tracks.
  double yOf(double place) {
    if (_edges.isEmpty || place <= 0) return place;
    final last = _edges.length - 1;
    if (place >= last) return height + place - last;
    final whole = place.floor();
    final from = _edges[whole];
    return from + (place - whole) * (_edges[whole + 1] - from);
  }
}
