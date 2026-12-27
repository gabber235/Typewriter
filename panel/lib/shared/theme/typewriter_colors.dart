import "package:typewriter_panel/typewriter_panel.dart";

/// Semantic colors for panel surfaces, content, feedback, and interaction.
///
/// This extension is installed by the panel theme and is the preferred source
/// for Typewriter specific colors. The paired `on` values are selected for
/// contrast against their corresponding color or container. Use
/// `BuildContext.colors` in widgets instead of reconstructing colors from
/// `ColorScheme`.
@immutable
class TypewriterColors extends ThemeExtension<TypewriterColors> {
  const TypewriterColors({
    required this.brand,
    required this.onBrand,
    required this.brandContainer,
    required this.onBrandContainer,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.accentTint,
    required this.ground,
    required this.canvas,
    required this.panel,
    required this.surface,
    required this.surfaceContainer,
    required this.surfaceRaised,
    required this.surfaceEmphasized,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.contentHelper,
    required this.contentDisabled,
    required this.contentBrand,
    required this.contentAccent,
    required this.contentInfo,
    required this.contentSuccess,
    required this.contentWarning,
    required this.contentDanger,
    required this.border,
    required this.borderSubtle,
    required this.divider,
    required this.focusRing,
    required this.selection,
    required this.selectionContainer,
    required this.onSelectionContainer,
    required this.shadow,
    required this.scrim,
    required this.info,
    required this.infoContainer,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.danger,
    required this.onDanger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.online,
    required this.offline,
  });

  final Color brand;
  final Color onBrand;
  final Color brandContainer;
  final Color onBrandContainer;
  final Color accent;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;

  /// Quiet accent fill behind [contentAccent] text.
  final Color accentTint;

  /// What the bar, the sidebar and the page stand on.
  final Color ground;

  /// The page itself.
  final Color canvas;
  final Color panel;
  final Color surface;
  final Color surfaceContainer;
  final Color surfaceRaised;
  final Color surfaceEmphasized;
  final Color contentPrimary;
  final Color contentSecondary;

  /// The quietest readable text, for the help under an input.
  ///
  /// This color assumes [canvas]. On other surfaces, use the field's helper
  /// text style to adjust the contrast against the background.
  final Color contentHelper;
  final Color contentDisabled;

  /// Brand color for action labels and outlines drawn directly on a surface.
  ///
  /// Use [brand] for fills instead.
  final Color contentBrand;

  /// Accent color for text drawn on [accentTint].
  ///
  /// Use [accent] for fills instead.
  final Color contentAccent;

  /// Information color for short feedback text and its icon.
  ///
  /// Use [info] for the borders and fills around it instead.
  final Color contentInfo;

  /// Success color for short feedback text and its icon.
  ///
  /// Use [success] for the borders and fills around it instead.
  final Color contentSuccess;

  /// Warning color for short feedback text and its icon.
  ///
  /// Use [warning] for the borders and fills around it instead.
  final Color contentWarning;

  /// Danger color for error messages and the labels of destructive actions
  /// without a fill.
  ///
  /// Use [danger] for the borders and fills around it instead.
  final Color contentDanger;
  final Color border;
  final Color borderSubtle;
  final Color divider;

  /// Outline of the control that holds keyboard focus.
  final Color focusRing;
  final Color selection;
  final Color selectionContainer;
  final Color onSelectionContainer;
  final Color shadow;
  final Color scrim;
  final Color info;
  final Color infoContainer;
  final Color success;
  final Color onSuccess;
  final Color warning;
  final Color danger;
  final Color onDanger;
  final Color dangerContainer;
  final Color onDangerContainer;
  final Color online;
  final Color offline;

  @override
  TypewriterColors copyWith({
    Color? brand,
    Color? onBrand,
    Color? brandContainer,
    Color? onBrandContainer,
    Color? accent,
    Color? onAccent,
    Color? accentContainer,
    Color? onAccentContainer,
    Color? accentTint,
    Color? ground,
    Color? canvas,
    Color? panel,
    Color? surface,
    Color? surfaceContainer,
    Color? surfaceRaised,
    Color? surfaceEmphasized,
    Color? contentPrimary,
    Color? contentSecondary,
    Color? contentHelper,
    Color? contentDisabled,
    Color? contentBrand,
    Color? contentAccent,
    Color? contentInfo,
    Color? contentSuccess,
    Color? contentWarning,
    Color? contentDanger,
    Color? border,
    Color? borderSubtle,
    Color? divider,
    Color? focusRing,
    Color? selection,
    Color? selectionContainer,
    Color? onSelectionContainer,
    Color? shadow,
    Color? scrim,
    Color? info,
    Color? infoContainer,
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? danger,
    Color? onDanger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? online,
    Color? offline,
  }) => TypewriterColors(
    brand: brand ?? this.brand,
    onBrand: onBrand ?? this.onBrand,
    brandContainer: brandContainer ?? this.brandContainer,
    onBrandContainer: onBrandContainer ?? this.onBrandContainer,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentContainer: accentContainer ?? this.accentContainer,
    onAccentContainer: onAccentContainer ?? this.onAccentContainer,
    accentTint: accentTint ?? this.accentTint,
    ground: ground ?? this.ground,
    canvas: canvas ?? this.canvas,
    panel: panel ?? this.panel,
    surface: surface ?? this.surface,
    surfaceContainer: surfaceContainer ?? this.surfaceContainer,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    surfaceEmphasized: surfaceEmphasized ?? this.surfaceEmphasized,
    contentPrimary: contentPrimary ?? this.contentPrimary,
    contentSecondary: contentSecondary ?? this.contentSecondary,
    contentHelper: contentHelper ?? this.contentHelper,
    contentDisabled: contentDisabled ?? this.contentDisabled,
    contentBrand: contentBrand ?? this.contentBrand,
    contentAccent: contentAccent ?? this.contentAccent,
    contentInfo: contentInfo ?? this.contentInfo,
    contentSuccess: contentSuccess ?? this.contentSuccess,
    contentWarning: contentWarning ?? this.contentWarning,
    contentDanger: contentDanger ?? this.contentDanger,
    border: border ?? this.border,
    borderSubtle: borderSubtle ?? this.borderSubtle,
    divider: divider ?? this.divider,
    focusRing: focusRing ?? this.focusRing,
    selection: selection ?? this.selection,
    selectionContainer: selectionContainer ?? this.selectionContainer,
    onSelectionContainer: onSelectionContainer ?? this.onSelectionContainer,
    shadow: shadow ?? this.shadow,
    scrim: scrim ?? this.scrim,
    info: info ?? this.info,
    infoContainer: infoContainer ?? this.infoContainer,
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    onDanger: onDanger ?? this.onDanger,
    dangerContainer: dangerContainer ?? this.dangerContainer,
    onDangerContainer: onDangerContainer ?? this.onDangerContainer,
    online: online ?? this.online,
    offline: offline ?? this.offline,
  );

  @override
  TypewriterColors lerp(covariant TypewriterColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return copyWith(
      brand: l(brand, other.brand),
      onBrand: l(onBrand, other.onBrand),
      brandContainer: l(brandContainer, other.brandContainer),
      onBrandContainer: l(onBrandContainer, other.onBrandContainer),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentContainer: l(accentContainer, other.accentContainer),
      onAccentContainer: l(onAccentContainer, other.onAccentContainer),
      accentTint: l(accentTint, other.accentTint),
      ground: l(ground, other.ground),
      canvas: l(canvas, other.canvas),
      panel: l(panel, other.panel),
      surface: l(surface, other.surface),
      surfaceContainer: l(surfaceContainer, other.surfaceContainer),
      surfaceRaised: l(surfaceRaised, other.surfaceRaised),
      surfaceEmphasized: l(surfaceEmphasized, other.surfaceEmphasized),
      contentPrimary: l(contentPrimary, other.contentPrimary),
      contentSecondary: l(contentSecondary, other.contentSecondary),
      contentHelper: l(contentHelper, other.contentHelper),
      contentDisabled: l(contentDisabled, other.contentDisabled),
      contentBrand: l(contentBrand, other.contentBrand),
      contentAccent: l(contentAccent, other.contentAccent),
      contentInfo: l(contentInfo, other.contentInfo),
      contentSuccess: l(contentSuccess, other.contentSuccess),
      contentWarning: l(contentWarning, other.contentWarning),
      contentDanger: l(contentDanger, other.contentDanger),
      border: l(border, other.border),
      borderSubtle: l(borderSubtle, other.borderSubtle),
      divider: l(divider, other.divider),
      focusRing: l(focusRing, other.focusRing),
      selection: l(selection, other.selection),
      selectionContainer: l(selectionContainer, other.selectionContainer),
      onSelectionContainer: l(onSelectionContainer, other.onSelectionContainer),
      shadow: l(shadow, other.shadow),
      scrim: l(scrim, other.scrim),
      info: l(info, other.info),
      infoContainer: l(infoContainer, other.infoContainer),
      success: l(success, other.success),
      onSuccess: l(onSuccess, other.onSuccess),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      onDanger: l(onDanger, other.onDanger),
      dangerContainer: l(dangerContainer, other.dangerContainer),
      onDangerContainer: l(onDangerContainer, other.onDangerContainer),
      online: l(online, other.online),
      offline: l(offline, other.offline),
    );
  }
}
