import "package:typewriter_panel/typewriter_panel.dart";

/// One search for the command palette to show, which can end with a [T].
final class PaletteRequest<T> {
  const PaletteRequest({
    required SearchContributionBuilder<T> this.contributionBuilder,
    this.hint = "Search",
    this.rowRenderers = const {},
    this.openableSections = false,
    this.onQueryChanged,
    this.onBack,
    this.fieldStyle = const PaletteFieldStyle(),
  }) : borrowed = null;

  /// Shows the search of [controller], which its owner keeps when this ends.
  ///
  /// The field around it has a mark only once a person moves to a result.
  const PaletteRequest.borrowed(SearchController<T> controller)
    : borrowed = controller,
      contributionBuilder = null,
      hint = "Search",
      rowRenderers = const {},
      openableSections = false,
      onQueryChanged = null,
      onBack = null,
      fieldStyle = const PaletteFieldStyle();

  /// Starts the search, null when it is [borrowed].
  final SearchContributionBuilder<T>? contributionBuilder;
  final SearchController<T>? borrowed;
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
    this.defaultIcon = true,
  });

  final FieldLook look;

  /// Whether the search icon stands before a query without an icon of its own.
  final bool defaultIcon;
}
