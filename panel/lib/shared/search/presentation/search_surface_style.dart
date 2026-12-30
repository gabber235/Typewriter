import "package:typewriter_panel/typewriter_panel.dart";

/// How the results of a search are spaced and how they come and go.
enum SearchResultLayout {
  /// Filled rows under the query of the command palette, which change at once.
  palette,

  /// Close results inside a field, which move softly while a person types.
  inline;

  static SearchResultLayout of(BuildContext context) =>
      SearchSurfaceAppearance.maybeOf(context)?.results ?? palette;
}

class SearchSurfaceStyle {
  const SearchSurfaceStyle({
    this.constraints,
    this.shape,
    this.fill,
    this.padding,
    this.results = SearchResultLayout.palette,
  });
  final BoxConstraints? constraints;
  final ShapeBorder? shape;
  final Color? fill;
  final EdgeInsetsGeometry? padding;
  final SearchResultLayout results;
}

class SearchSurfaceAppearance extends InheritedWidget {
  const SearchSurfaceAppearance({
    required this.style,
    required super.child,
    super.key,
  });
  final SearchSurfaceStyle style;
  static SearchSurfaceStyle? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SearchSurfaceAppearance>()
      ?.style;
  @override
  bool updateShouldNotify(SearchSurfaceAppearance oldWidget) =>
      style != oldWidget.style;
}
