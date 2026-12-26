import "package:typewriter_panel/typewriter_panel.dart";

/// Applies panel wide Material component defaults to [base].
///
/// [colors], [spacing], [shapes], and [states] must come from the same theme
/// build. Keeping these inputs explicit prevents component defaults from
/// silently diverging from the extensions exposed to widgets.
ThemeData applyComponentThemes(
  ThemeData base,
  TypewriterColors colors,
  TypewriterSpacing spacing,
  TypewriterShapes shapes,
  TypewriterStateTokens states,
) {
  final surfaceColor = colors.surface;
  final input = InputDecorationTheme(
    contentPadding: EdgeInsets.symmetric(horizontal: spacing.space3),
    border: OutlineInputBorder(
      borderRadius: shapes.mediumBorderRadius,
      borderSide: BorderSide.none,
    ),
    fillColor: Color.alphaBlend(
      base.brightness == Brightness.light
          ? colors.contentPrimary.withValues(alpha: 0.05)
          : colors.shadow.withValues(alpha: 0.2),
      surfaceColor,
    ),
    filled: true,
    hoverColor: colors.shadow.withValues(alpha: 0.1),
    errorStyle: base.textTheme.bodySmall?.copyWith(color: colors.contentDanger),
    hintStyle: base.textTheme.bodyLarge?.copyWith(
      color: colors.contentPrimary.withValues(alpha: 0.6),
    ),
    prefixIconColor: colors.contentPrimary.withValues(alpha: 0.6),
    errorBorder: OutlineInputBorder(
      borderRadius: shapes.mediumBorderRadius,
      borderSide: BorderSide(color: colors.danger, width: 2),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: shapes.mediumBorderRadius,
      borderSide: BorderSide(color: colors.danger, width: 2),
    ),
    helperStyle: WidgetStateTextStyle.resolveWith(
      (values) => (base.textTheme.bodySmall ?? const TextStyle()).copyWith(
        color: values.contains(WidgetState.disabled)
            ? colors.contentDisabled
            : colors.contentHelper,
        fontStyle: .italic,
        letterSpacing: 0.3,
      ),
    ),
  );
  ButtonStyle button(Color foreground, {Color? overlay}) => ButtonStyle(
    foregroundColor: WidgetStateProperty.resolveWith(
      (values) => values.contains(WidgetState.disabled)
          ? colors.contentDisabled
          : foreground,
    ),
    overlayColor: states.overlay(overlay ?? foreground),
    shape: WidgetStatePropertyAll(shapes.mediumShape),
    textStyle: WidgetStatePropertyAll(base.textTheme.labelLarge),
  );
  ButtonStyle textButton(
    Color foreground, {
    Color? overlay,
  }) => button(foreground, overlay: overlay).copyWith(
    textStyle: WidgetStatePropertyAll(base.textTheme.buttonLabel),
    // Keep the 40 px minimum on desktop too. Dense controls can still opt in
    // to compact spacing through their own ButtonStyle.
    visualDensity: VisualDensity.standard,
  );
  // The panel's own menu draws the same shape in `context_menu_panel.dart`.
  const menuShape = WidgetStatePropertyAll<OutlinedBorder>(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
  );
  return base.copyWith(
    scaffoldBackgroundColor: colors.canvas,
    hoverColor: colors.contentPrimary.withValues(alpha: states.hoverOpacity),
    focusColor: colors.focusRing.withValues(alpha: states.focusOpacity),
    highlightColor: colors.contentPrimary.withValues(
      alpha: states.pressedOpacity,
    ),
    splashColor: colors.contentPrimary.withValues(alpha: states.pressedOpacity),
    inputDecorationTheme: input,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.canvas,
      foregroundColor: colors.contentPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: colors.contentPrimary,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceRaised,
      shape: shapes.largeShape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceRaised,
      modalBarrierColor: colors.scrim.withValues(alpha: 0.54),
      shape: shapes.largeShape,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surfaceEmphasized,
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(
        color: colors.contentPrimary,
      ),
      shape: shapes.mediumShape,
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: DividerThemeData(color: colors.divider, thickness: 1),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors.selection,
      selectionColor: colors.selectionContainer,
      selectionHandleColor: colors.selection,
    ),
    tooltipTheme: TooltipThemeData(
      preferBelow: false,
      triggerMode: TooltipTriggerMode.longPress,
      verticalOffset: spacing.space8,
      waitDuration: 100.ms,
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.16),
            blurRadius: spacing.space1,
            offset: const Offset(0, 2),
          ),
        ],
        borderRadius: shapes.mediumBorderRadius,
      ),
      textStyle: base.textTheme.bodySmall?.copyWith(
        color: colors.contentPrimary,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.brand,
      linearTrackColor: colors.surfaceEmphasized,
      circularTrackColor: colors.surfaceEmphasized,
      strokeCap: StrokeCap.round,
    ),
    listTileTheme: ListTileThemeData(
      shape: shapes.mediumShape,
      contentPadding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
      textColor: colors.contentPrimary,
      iconColor: colors.contentSecondary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: textButton(colors.onBrand).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (values) => values.contains(WidgetState.disabled)
              ? colors.brand.withValues(alpha: states.disabledContainerOpacity)
              : colors.brand,
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: textButton(colors.onBrand).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (values) => values.contains(WidgetState.disabled)
              ? colors.brand.withValues(alpha: states.disabledContainerOpacity)
              : colors.brand,
        ),
        elevation: WidgetStateProperty.resolveWith(
          (values) => values.contains(WidgetState.disabled) ? 0 : 1,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: textButton(colors.contentBrand, overlay: colors.brand),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: textButton(colors.contentBrand, overlay: colors.brand).copyWith(
        side: WidgetStateProperty.resolveWith(
          (values) => BorderSide(
            color: values.contains(WidgetState.disabled)
                ? colors.brand.withValues(
                    alpha: states.disabledContainerOpacity,
                  )
                : colors.contentBrand,
          ),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: button(colors.contentPrimary).copyWith(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        iconSize: const WidgetStatePropertyAll(18),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.brandContainer,
      foregroundColor: colors.onBrandContainer,
      disabledElevation: 0,
      shape: shapes.largeShape,
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: button(colors.contentPrimary).copyWith(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
        ),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: spacing.space2,
            vertical: spacing.space1,
          ),
        ),
        iconSize: const WidgetStatePropertyAll(18),
        textStyle: WidgetStatePropertyAll(base.textTheme.labelMedium),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceRaised),
        shape: menuShape,
        elevation: const WidgetStatePropertyAll(6),
        shadowColor: WidgetStatePropertyAll(colors.shadow),
        visualDensity: VisualDensity.defaultDensityForPlatform(
          defaultTargetPlatform,
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: input,
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceRaised),
        shape: menuShape,
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        elevation: const WidgetStatePropertyAll(6),
        shadowColor: WidgetStatePropertyAll(colors.shadow),
        minimumSize: const WidgetStatePropertyAll(Size(112, 0)),
        maximumSize: const WidgetStatePropertyAll(Size.infinite),
        visualDensity: VisualDensity.standard,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surfaceContainer,
      selectedColor: colors.selectionContainer,
      side: BorderSide.none,
      shape: shapes.pill,
      labelStyle: base.textTheme.chipLabel,
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: base.textTheme.labelLarge,
      unselectedLabelStyle: base.textTheme.labelLarge,
      labelColor: colors.onSelectionContainer,
      unselectedLabelColor: colors.contentSecondary,
      indicator: ShapeDecoration(
        color: colors.selectionContainer,
        shape: shapes.pill,
      ),
      indicatorAnimation: TabIndicatorAnimation.elastic,
      splashBorderRadius: BorderRadius.circular(100),
      splashFactory: InkSplash.splashFactory,
      labelPadding: EdgeInsets.symmetric(horizontal: spacing.space2),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceContainer,
      shape: shapes.mediumShape,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((values) {
        if (values.contains(WidgetState.disabled)) {
          return colors.brand.withValues(
            alpha: states.disabledContainerOpacity,
          );
        }
        return values.contains(WidgetState.selected) ? colors.brand : null;
      }),
      checkColor: WidgetStateProperty.resolveWith(
        (values) => values.contains(WidgetState.disabled)
            ? colors.contentDisabled
            : colors.onBrand,
      ),
      overlayColor: states.overlay(colors.brand),
      shape: shapes.smallShape,
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((values) {
        if (values.contains(WidgetState.disabled)) {
          return colors.contentPrimary.withValues(
            alpha: states.disabledForegroundOpacity,
          );
        }
        return values.contains(WidgetState.selected)
            ? colors.brand
            : colors.contentSecondary;
      }),
      overlayColor: states.overlay(colors.brand),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((values) {
        if (values.contains(WidgetState.disabled)) {
          return colors.contentDisabled;
        }
        return values.contains(WidgetState.selected)
            ? colors.onBrand
            : colors.contentSecondary;
      }),
      trackColor: WidgetStateProperty.resolveWith((values) {
        if (values.contains(WidgetState.disabled)) {
          return colors.contentPrimary.withValues(
            alpha: states.disabledContainerOpacity,
          );
        }
        return values.contains(WidgetState.selected)
            ? colors.brand
            : colors.surfaceEmphasized;
      }),
      overlayColor: states.overlay(colors.brand),
    ),
  );
}
