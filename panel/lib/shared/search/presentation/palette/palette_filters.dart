import "package:typewriter_panel/typewriter_panel.dart";

/// The most filters offered under the query, however wide it is.
const _mostFilters = 8;

const _textSize = 13.0;
const _gap = 6.0;
const _padding = 10.0;
const _iconSize = 15.0;
const _iconGap = 5.0;
const _moreGap = 2.0;

/// The filters that can narrow the results, on one line.
///
/// It offers as many as fit, and the rest are behind "More". A filter keeps its
/// place while it is used, so the row never moves under the pointer.
class PaletteFilters extends StatelessWidget {
  const PaletteFilters({
    required this.filters,
    required this.onFilter,
    required this.onMore,
    this.used = const {},
    this.open,
    super.key,
  });

  final List<KeyValueSelectorDefinition> filters;

  /// The IDs of the filters that narrow the results now.
  final Set<String> used;

  /// The ID of the filter that is being filled in or typed.
  final String? open;
  final ValueChanged<KeyValueSelectorDefinition> onFilter;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelMedium
        ?.copyWith(fontSize: _textSize);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.space3,
        0,
        context.spacing.space3,
        context.spacing.space1,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shown = _fitting(context, text, constraints.maxWidth);
          return Row(
            spacing: _gap,
            children: [
              for (final filter in filters.take(shown))
                _FilterChip(
                  onPressed: () => onFilter(filter),
                  tooltip:
                      filter.description ??
                      "Filter by ${filter.label.toLowerCase()}",
                  look: filter.id == open
                      ? _ChipLook.open
                      : used.contains(filter.id)
                      ? _ChipLook.used
                      : _ChipLook.idle,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: _iconGap,
                    children: [
                      Icones.value(filter.shownIcon, size: _iconSize),
                      Text(filter.label, style: text),
                    ],
                  ),
                ),
              if (shown < filters.length)
                _FilterChip(
                  onPressed: onMore,
                  tooltip: "Find another filter",
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: _moreGap,
                    children: [
                      Text("More", style: text),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: _iconSize,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// How many of [filters] fit in [width], beside "More" when some do not.
  int _fitting(BuildContext context, TextStyle? style, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    // Every part but the last has a gap behind it, so one more gap fits.
    final room = width + _gap;
    final ends = <double>[];
    for (final filter in filters.take(_mostFilters)) {
      ends.add(
        (ends.lastOrNull ?? 0) +
            _iconSize +
            _iconGap +
            measure(filter.label) +
            2 * _padding +
            _gap,
      );
    }
    if (ends.length == filters.length && (ends.lastOrNull ?? 0) <= room) {
      return ends.length;
    }
    final more = measure("More") + _moreGap + _iconSize + 2 * _padding + _gap;
    return ends.where((end) => end + more <= room).length;
  }
}

enum _ChipLook { idle, used, open }

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.onPressed,
    required this.tooltip,
    required this.child,
    this.look = _ChipLook.idle,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final _ChipLook look;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      tooltip: tooltip,
      selected: look != _ChipLook.idle,
      radius: 8,
      fill: look == _ChipLook.open ? colors.infoContainer : null,
      color: switch (look) {
        _ChipLook.idle => colors.contentSecondary,
        _ChipLook.used => colors.contentInfo,
        _ChipLook.open => colors.contentInfo.readableOn(colors.infoContainer),
      },
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _padding),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30),
          child: Align(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}
