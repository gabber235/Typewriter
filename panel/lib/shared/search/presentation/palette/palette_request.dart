import "package:typewriter_panel/typewriter_panel.dart";

/// One search for the command palette to show, which can end with a [T].
final class PaletteRequest<T> {
  const PaletteRequest({
    required this.contributionBuilder,
    this.hint = "Search",
    this.rowRenderers = const {},
    this.openableSections = false,
    this.onQueryChanged,
    this.onBack,
    this.fieldStyle = const PaletteFieldStyle(),
  });

  final SearchContributionBuilder<T> contributionBuilder;
  final String hint;
  final Map<String, SearchResultRowBuilder> rowRenderers;

  /// Whether each group of results can be shown on its own as a full list.
  final bool openableSections;
  final ValueChanged<String>? onQueryChanged;

  /// Goes back to what was asked before this. The search ends first.
  final VoidCallback? onBack;
  final PaletteFieldStyle fieldStyle;
}

/// How the query field looks for a search that belongs to a styled control.
final class PaletteFieldStyle {
  const PaletteFieldStyle({
    this.look = const FieldLook(),
    this.text,
    this.alignment = TextAlign.start,
    this.defaultIcon = true,
  });

  final FieldLook look;
  final TextStyle? text;
  final TextAlign alignment;

  /// Whether the search icon stands before a query without an icon of its own.
  final bool defaultIcon;
}
