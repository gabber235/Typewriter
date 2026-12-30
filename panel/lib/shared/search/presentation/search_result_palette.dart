import "package:typewriter_panel/typewriter_panel.dart";

part "search_result_palette.freezed.dart";

/// The colors of one search result in its current state.
///
/// They derive from the accent of the result and the surface it lies on, so a
/// result keeps its own hue and stays readable on any surface. Focus and
/// selection are independent: selection sets the fill and icon tile, focus the
/// outline, which has the color of [ink].
@freezed
abstract class SearchResultPalette with _$SearchResultPalette {
  const factory SearchResultPalette({
    /// The translucent fill of the row, painted over the surface.
    required Color fill,

    /// The accent as text on the fill, for the name, kind and outline.
    required Color ink,

    /// The kind of result, below the name.
    required Color kind,

    /// Text and shortcut hints that support the name.
    required Color secondary,

    /// The translucent fill of the icon tile, painted over [fill].
    required Color tile,

    /// The icon on [tile].
    required Color glyph,
  }) = _SearchResultPalette;

  factory SearchResultPalette.resolve(
    BuildContext context, {
    required Color accent,
    required SearchResultDensity density,
    required bool selected,
    required bool focused,
    bool available = true,
  }) {
    final surface = Surface.colorOf(context);
    final dark =
        ThemeData.estimateBrightnessForColor(surface) == Brightness.dark;
    final filled = density.filled;
    final hue = Color.alphaBlend(
      available ? accent : context.colors.contentSecondary,
      surface,
    );

    // A dark surface is too deep for a tint to stand out as a selection, so a
    // selected row there also rises a step.
    final raise = context.colors.contentPrimary.withValues(
      alpha: dark ? 0.075 : 0,
    );
    final strong = hue.readableOn(
      Color.alphaBlend(raise, surface),
      contrast: dark ? 7.8 : 5.35,
    );
    final tint = dark ? strong : hue;
    final strength = switch ((selected, focused)) {
      (true, _) => dark ? 0.30 : 0.20,
      (false, true) => dark ? 0.12 : 0.095,
      (false, false) when filled => dark ? 0.077 : 0.065,
      _ => 0.0,
    };
    final wash = tint.withValues(alpha: strength);
    final fill = selected ? Color.alphaBlend(wash, raise) : wash;
    final background = Color.alphaBlend(fill, surface);
    final ink = hue.readableOn(
      background,
      contrast: switch ((dark, selected)) {
        (false, _) => 5.25,
        (true, true) => 5.65,
        (true, false) => 7.25,
      },
    );
    final tile = selected ? strong : ink.withValues(alpha: filled ? 0.115 : 0);
    final secondary = Color.alphaBlend(
      context.colors.contentSecondary.withValues(alpha: 0.9),
      background,
    ).readableOn(background, contrast: dark ? 5.8 : 5);
    return SearchResultPalette(
      fill: fill,
      ink: available ? ink : secondary,
      // A hue of its own already sets the kind apart from the details. Without
      // one it would be as loud as the name.
      kind: available && ink.hasHue ? ink : secondary,
      secondary: secondary,
      tile: tile,
      glyph: (selected ? surface : ink).readableOn(
        Color.alphaBlend(tile, background),
        contrast: 4.7,
      ),
    );
  }
}

/// Gives the parts of a search result its [palette] and [density].
class SearchResultScope extends InheritedWidget {
  const SearchResultScope({
    required this.palette,
    required this.density,
    required super.child,
    super.key,
  });

  final SearchResultPalette palette;
  final SearchResultDensity density;

  /// The scope of the result around [context].
  ///
  /// A part shown on its own looks like an idle row.
  static SearchResultScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SearchResultScope>() ??
      SearchResultScope(
        palette: SearchResultPalette.resolve(
          context,
          accent: Theme.of(context).colorScheme.primary,
          density: SearchResultDensity.row,
          selected: false,
          focused: false,
        ),
        density: SearchResultDensity.row,
        child: const SizedBox.shrink(),
      );

  @override
  bool updateShouldNotify(SearchResultScope oldWidget) =>
      palette != oldWidget.palette || density != oldWidget.density;
}

extension on Color {
  /// Whether this reads as a color rather than as white, gray or black.
  bool get hasHue => max(r, max(g, b)) - min(r, min(g, b)) > 0.08;
}
