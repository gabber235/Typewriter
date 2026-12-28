import "package:typewriter_panel/typewriter_panel.dart";

/// Where a drag over the lines of a [ResourceOutline] would land, and how to
/// show it: a line between two others, or a folder that takes it in.
@immutable
final class OutlineLanding {
  const OutlineLanding.between(
    this.spot, {
    required this.gap,
    required this.depth,
  }) : into = null;

  const OutlineLanding.into(OutlineFolder this.into, this.spot)
    : gap = null,
      depth = 0;

  final OutlineSpot spot;

  /// How many lines stand above the landing line, or null inside [into].
  final int? gap;

  /// How many folders the landing line stands in.
  final int depth;
  final OutlineFolder? into;

  /// The landing at [y], counted in lines from the top of [lines].
  ///
  /// The end of a folder and the place after it are between the same two
  /// lines. There [depth], how far in the pointer is, tells which one it is.
  /// While a filter hides lines, only folders take something in: a place
  /// between two lines would not tell what is hidden there.
  static OutlineLanding? at(
    List<OutlineItem> lines, {
    required double y,
    required int depth,
    bool filtered = false,
  }) {
    final index = y.floor();
    if (index < 0) return null;
    if (index < lines.length) {
      final item = lines[index];
      final part = y - index;
      if (item is OutlineFolder && (filtered || part > 0.25 && part < 0.75)) {
        return OutlineLanding.into(item, OutlineSpot(item.path));
      }
      if (filtered) return null;
      return _between(lines, part < 0.5 ? index : index + 1, depth);
    }
    return filtered ? null : _between(lines, lines.length, depth);
  }

  static OutlineLanding _between(List<OutlineItem> lines, int gap, int wanted) {
    final above = gap == 0 ? null : lines[gap - 1];
    final below = gap == lines.length ? null : lines[gap];
    final least = below?.depth ?? 0;
    final depth = wanted.clamp(least, max(least, above?.depth ?? 0)).toInt();
    if (below != null && depth == least) {
      return OutlineLanding.between(
        OutlineSpot(below.parent!.path, before: below),
        gap: gap,
        depth: depth,
      );
    }
    final beside = above == null
        ? null
        : [...above.folders, above].elementAtOrNull(depth);
    return OutlineLanding.between(
      OutlineSpot(beside?.parent?.path ?? ""),
      gap: gap,
      depth: depth,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OutlineLanding &&
      other.spot == spot &&
      other.gap == gap &&
      other.depth == depth &&
      other.into?.key == into?.key;

  @override
  int get hashCode => Object.hash(spot, gap, depth, into?.key);
}
