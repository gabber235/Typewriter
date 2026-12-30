import "package:typewriter_panel/typewriter_panel.dart";

/// How much room a result takes: a compact one in a dropdown, a row
/// everywhere else.
enum SearchResultDensity {
  compact(
    minHeight: 36,
    cornerRadius: 8,
    gap: 10,
    tileSize: 28,
    tileRadius: 7,
    iconSize: 18,
    titleSize: 14,
    detailSize: 12,
    lineGap: 2,
  ),
  row(
    minHeight: 46,
    cornerRadius: 9,
    gap: 10,
    tileSize: 31,
    tileRadius: 8,
    iconSize: 18,
    titleSize: 14,
    detailSize: 12,
    lineGap: 0,
    padding: 6,
    filled: true,
  );

  const SearchResultDensity({
    required this.minHeight,
    required this.cornerRadius,
    required this.gap,
    required this.tileSize,
    required this.tileRadius,
    required this.iconSize,
    required this.titleSize,
    required this.detailSize,
    required this.lineGap,
    this.padding = 8,
    this.filled = false,
  });

  final double minHeight;
  final double cornerRadius;

  /// The space before the icon, and between the icon, text and shortcut.
  final double gap;
  final double tileSize;
  final double tileRadius;
  final double iconSize;
  final double titleSize;
  final double detailSize;

  /// The space between the name and the line below it.
  final double lineGap;

  /// The space above and below the text.
  final double padding;

  /// Whether a result has a fill of its own while nothing happens to it.
  final bool filled;
}

/// The uniform chrome of a search result or picker row: a [title] with an
/// [accent] and [leading] icon, and below the title a [kindLabel] followed by
/// optional [body] details and [footer].
///
/// The entire row owns activation. Supplied leading, body and footer content is
/// decorative: focus and pointer input are excluded so portable presentations
/// cannot install competing child interactions inside a search result.
final class SearchResultRow extends StatelessWidget {
  const SearchResultRow({
    required this.row,
    required this.density,
    this.title,
    this.body,
    this.accent,
    this.leading,
    this.kindLabel = "",
    this.footer,
    this.available = true,
    super.key,
  }) : assert(title != null || body != null);

  final SearchResultRowContext row;
  final SearchResultDensity density;

  /// The name of the result, such as a resource label.
  final String? title;

  /// Details below the title, or what takes its place without a title.
  final Widget? body;
  final Color? accent;
  final Widget? leading;
  final String kindLabel;
  final Widget? footer;

  /// Whether the result can be used now. One that cannot loses its color.
  final bool available;

  Widget decorative(Widget child) =>
      ExcludeFocus(child: IgnorePointer(child: child));

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return SearchResultCard(
      color: accent ?? Theme.of(context).colorScheme.primary,
      density: density,
      selected: row.selected,
      focused: row.focused,
      available: available,
      onTap: row.onTap,
      prefix: leading == null && !row.loading
          ? null
          : SearchResultIconTile(
              loading: row.loading,
              icon: decorative(leading ?? const SizedBox.shrink()),
            ),
      content: decorative(
        SearchResultSummary(
          name: title == null ? body! : SearchResultTitle(title: title),
          kindLabel: kindLabel,
          details: [if (title != null) ?body, ?footer],
        ),
      ),
      suffix: switch (row.shortcutActivator) {
        null => null,
        final activator => SearchResultShortcut(activator: activator),
      },
    );
  }
}
