import "package:typewriter_panel/typewriter_panel.dart";

/// The most filters offered under the query, however wide it is.
const _mostFilters = 8;

const _textSize = 13.0;
const _gap = 6.0;
const _padding = 10.0;
const _iconSize = 15.0;
const _moreGap = 2.0;

/// The filters that can narrow the results now, on one line.
///
/// It offers as many as fit, and the rest are behind "More".
class PaletteFilters extends StatelessWidget {
  const PaletteFilters({
    required this.filters,
    required this.open,
    required this.onFilter,
    required this.onMore,
    super.key,
  });

  final List<KeyValueSelectorDefinition> filters;

  /// The ID of the filter that is being filled in.
  final String? open;
  final ValueChanged<KeyValueSelectorDefinition> onFilter;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final quiet = context.colors.contentSecondary;
    final text = Theme.of(context).textTheme.labelMedium
        ?.copyWith(fontSize: _textSize);
    final labelled =
        MediaQuery.sizeOf(context).width >= searchControlsNarrowWidth;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.space3,
        0,
        context.spacing.space3,
        context.spacing.space1,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shown = _fitting(
            context,
            text,
            constraints.maxWidth,
            labelled: labelled,
          );
          return Row(
            spacing: _gap,
            children: [
              if (labelled)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space1,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: _gap,
                    children: [
                      Icones(
                        MaterialSymbols.filter_list,
                        size: _iconSize,
                        color: quiet,
                      ),
                      Text("Filters", style: text?.copyWith(color: quiet)),
                    ],
                  ),
                ),
              for (final filter in filters.take(shown))
                _FilterChip(
                  onPressed: () => onFilter(filter),
                  tooltip: filter.description ?? "Filter by ${filter.key}",
                  pressed: filter.id == open,
                  filled: true,
                  child: Text(filter.key, style: text),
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
  int _fitting(
    BuildContext context,
    TextStyle? style,
    double width, {
    required bool labelled,
  }) {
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
    final room =
        width +
        _gap -
        (labelled ? 8 + _iconSize + 2 * _gap + measure("Filters") : 0);
    final ends = <double>[];
    for (final filter in filters.take(_mostFilters)) {
      ends.add(
        (ends.lastOrNull ?? 0) + measure(filter.key) + 2 * _padding + _gap,
      );
    }
    if (ends.length == filters.length && (ends.lastOrNull ?? 0) <= room) {
      return ends.length;
    }
    final more = measure("More") + _moreGap + _iconSize + 2 * _padding + _gap;
    return ends.where((end) => end + more <= room).length;
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.onPressed,
    required this.tooltip,
    required this.child,
    this.pressed = false,
    this.filled = false,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final Widget child;
  final bool pressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return MergeSemantics(
      child: Semantics(
        selected: pressed,
        child: Tooltip(
          message: tooltip,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: pressed
                  ? colors.infoContainer
                  : filled
                  ? colors.contentSecondary.withValues(alpha: 0.09)
                  : null,
              foregroundColor: pressed
                  ? colors.contentInfo.readableOn(colors.infoContainer)
                  : colors.contentPrimary,
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: _padding),
            ),
            onPressed: onPressed,
            child: child,
          ),
        ),
      ),
    );
  }
}
