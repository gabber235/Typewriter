import "package:typewriter_panel/typewriter_panel.dart";

/// The width two groups of color roles need beside each other at the normal
/// text size.
const _paletteWidth = 512.0;

class FoundationShowcase extends StatelessWidget {
  const FoundationShowcase({super.key});

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    return SizedBox(
      width: 1200,
      height: 900,
      child: ColoredBox(
        color: context.colors.canvas,
        child: SingleChildScrollView(
          // The page holds nothing to focus, so the keyboard scrolls it through
          // the primary controller.
          primary: true,
          padding: EdgeInsets.all(spacing.space6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const typography = _Typography();
              const palette = _Palette();
              final besideWidth = (constraints.maxWidth - spacing.space6) * 0.6;
              if (besideWidth < _scaledPaletteWidth(context)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing.space6,
                  children: const [typography, palette],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: spacing.space6,
                children: const [
                  Expanded(flex: 2, child: typography),
                  Expanded(flex: 3, child: palette),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

double _scaledPaletteWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_paletteWidth);

class _Typography extends StatelessWidget {
  const _Typography();

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, style) in [
          ("Display large", styles.displayLarge),
          ("Display medium", styles.displayMedium),
          ("Display small", styles.displaySmall),
          ("Headline large", styles.headlineLarge),
          ("Headline medium", styles.headlineMedium),
          ("Headline small", styles.headlineSmall),
          ("Title large", styles.titleLarge),
          ("Title medium", styles.titleMedium),
          ("Title small", styles.titleSmall),
          ("Body large", styles.bodyLarge),
          ("Body medium", styles.bodyMedium),
          ("Body small", styles.bodySmall),
          ("Label large", styles.labelLarge),
          ("Label medium", styles.labelMedium),
          ("Label small", styles.labelSmall),
        ])
          Text(name, style: style),
      ],
    );
  }
}

/// The color roles in four groups, two beside each other where they fit.
class _Palette extends StatelessWidget {
  const _Palette();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final actions = _ColorGroup("Actions & outlines", [
      _ColorRole("Brand", colors.brand),
      _ColorRole("Accent", colors.accent),
      _ColorRole("Selection", colors.selection),
      _ColorRole("Focus", colors.focusRing),
      _ColorRole("Border", colors.border),
      _ColorRole("Divider", colors.divider),
    ]);
    final surfaces = _ColorGroup("Surfaces", [
      _ColorRole("Canvas", colors.canvas, outlined: true),
      _ColorRole("Panel", colors.panel, outlined: true),
      _ColorRole("Surface", colors.surface, outlined: true),
      _ColorRole("Container", colors.surfaceContainer, outlined: true),
      _ColorRole("Raised", colors.surfaceRaised, outlined: true),
      _ColorRole("Emphasized", colors.surfaceEmphasized, outlined: true),
    ]);
    final feedback = _ColorGroup("Feedback & presence", [
      _ColorRole("Info", colors.info),
      _ColorRole("Success", colors.success),
      _ColorRole("Warning", colors.warning),
      _ColorRole("Danger", colors.danger),
      _ColorRole("Online", colors.online),
      _ColorRole("Offline", colors.offline),
    ]);
    final text = _ColorGroup("Text", [
      _ColorRole("Primary", colors.contentPrimary),
      _ColorRole("Secondary", colors.contentSecondary),
      _ColorRole(
        "Disabled",
        colors.contentDisabled,
        value: "Primary ${(colors.contentDisabled.a * 100).round()}%",
      ),
      _ColorRole("Action text", colors.contentBrand),
      _ColorRole("Info text", colors.contentInfo),
      _ColorRole("Success text", colors.contentSuccess),
      _ColorRole("Warning text", colors.contentWarning),
      _ColorRole("Error text", colors.contentDanger),
    ]);

    return LayoutBuilder(
      builder: (context, constraints) {
        final paired = constraints.maxWidth >= _scaledPaletteWidth(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: spacing.space6,
          children: paired
              ? [
                  for (final (left, right) in [
                    (actions, surfaces),
                    (feedback, text),
                  ])
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: spacing.space8,
                      children: [
                        Expanded(child: left),
                        Expanded(child: right),
                      ],
                    ),
                ]
              : [actions, surfaces, feedback, text],
        );
      },
    );
  }
}

class _ColorGroup extends StatelessWidget {
  const _ColorGroup(this.title, this.roles);

  final String title;
  final List<_ColorRole> roles;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: EdgeInsets.only(bottom: spacing.space2),
          padding: EdgeInsets.only(bottom: spacing.space2),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.colors.divider)),
          ),
          child: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        ...roles,
      ],
    );
  }
}

/// One color role: its swatch, its name and its value, which is the hex code
/// of [color] unless [value] says how the color derives from another role.
class _ColorRole extends StatelessWidget {
  const _ColorRole(this.name, this.color, {this.value, this.outlined = false});

  final String name;
  final Color color;
  final String? value;

  /// Whether an edge sets the swatch apart from the canvas it nearly matches.
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final styles = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Container(
        constraints: BoxConstraints(minHeight: spacing.space10),
        padding: EdgeInsets.symmetric(vertical: spacing.space1),
        child: Row(
          spacing: spacing.space3,
          children: [
            Container(
              width: 52,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                borderRadius: context.shapes.smallBorderRadius,
                border: outlined ? Border.all(color: colors.divider) : null,
              ),
            ),
            Expanded(
              // The value moves below the name when large text leaves no room
              // beside it.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: spacing.space3,
                children: [
                  Text(name, style: styles.labelLarge),
                  Text(
                    value ?? _hex(color),
                    style: styles.bodySmall?.technical.copyWith(
                      color: colors.contentSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _hex(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return "#${rgb.toRadixString(16).padLeft(6, "0").toUpperCase()}";
}
