import "package:typewriter_panel/typewriter_panel.dart";

const _headingFamily = "Lilex";
const _textFamily = "IBMPlexSans";

/// The weight of bold text inside a paragraph.
const boldWeight = FontVariation("wght", 700);

TextStyle _style(String family, double size, double height, double weight) =>
    TextStyle(
      fontFamily: family,
      fontSize: size,
      height: height / size,
      fontVariations: [FontVariation("wght", weight)],
    );

/// Builds the complete text hierarchy used by the panel.
///
/// Display, headline, and title roles use Lilex for the product's technical
/// visual language. Body and label roles use IBM Plex Sans for readable prose
/// and controls. Only major headings are bold, and no role is smaller than 12.
/// Line heights are explicit so dense editor layouts remain stable.
///
/// Every role sets its weight through [TextStyle.fontVariations], so a local
/// [TextStyle.fontWeight] has no effect on it.
TextTheme buildTypewriterTextTheme() => TextTheme(
  displayLarge: _style(_headingFamily, 40, 48, 700),
  displayMedium: _style(_headingFamily, 36, 44, 700),
  displaySmall: _style(_headingFamily, 32, 40, 700),
  headlineLarge: _style(_headingFamily, 28, 36, 700),
  headlineMedium: _style(_headingFamily, 26, 34, 700),
  headlineSmall: _style(_headingFamily, 22, 30, 600),
  titleLarge: _style(_headingFamily, 20, 28, 600),
  titleMedium: _style(_headingFamily, 16, 24, 600),
  titleSmall: _style(_headingFamily, 14, 20, 600),
  bodyLarge: _style(_textFamily, 16, 24, 400),
  bodyMedium: _style(_textFamily, 14, 20, 400),
  bodySmall: _style(_textFamily, 12, 16, 400),
  labelLarge: _style(_textFamily, 14, 20, 500),
  labelMedium: _style(_textFamily, 13, 18, 500),
  labelSmall: _style(_textFamily, 12, 16, 500),
);

/// The vertical metrics of IBM Plex Sans, as fractions of the font size. The
/// font file holds them as 1025, 275 and 698 of 1000 units per em.
const _textAscent = 1.025;
const _textDescent = 0.275;
const _textCapitalHeight = 0.698;

/// The line height at which the capitals of IBM Plex Sans sit in the exact
/// middle of a line.
///
/// Proportional leading divides a line of height `h` by the font's metrics, so
/// the baseline lies at `h * ascent / (ascent + descent)`. The capitals are
/// centered when that is half a capital height below the middle, `h / 2`.
/// Solving for `h` gives this height, about 1.21.
const _centeredCapitalsHeight =
    _textCapitalHeight *
    (_textAscent + _textDescent) /
    (_textAscent - _textDescent);

/// Labels with their capitals centered in the line, so a control that centers
/// its label centers what a person sees of it.
extension ControlLabelStyles on TextTheme {
  /// The medium label for a chip.
  TextStyle? get chipLabel => labelMedium?._withCenteredCapitals;
}

extension on TextStyle {
  /// This IBM Plex Sans style, for a single line inside a control.
  TextStyle get _withCenteredCapitals => copyWith(
    height: _centeredCapitalsHeight,
    leadingDistribution: TextLeadingDistribution.proportional,
  );
}

extension TechnicalTextStyle on TextStyle {
  /// This body or label style in the technical typeface, for code, formulas,
  /// and identifiers a person reads character by character.
  TextStyle get technical => copyWith(fontFamily: _headingFamily);
}

extension StrongTextStyle on TextStyle {
  /// This style with bolder letters, for a word that matters in a line.
  TextStyle get strong => copyWith(fontVariations: const [boldWeight]);
}
