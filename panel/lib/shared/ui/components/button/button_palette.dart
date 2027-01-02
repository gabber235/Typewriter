import "package:typewriter_panel/typewriter_panel.dart";

/// How strongly a button asks for attention.
enum ButtonStrength {
  /// Filled with its color: the one action a place is about.
  solid,

  /// A tint of its color: an action that matters, beside others that do too.
  soft,

  /// Only its label until a person reaches it: everything that may be ignored.
  plain,
}

/// The colors of one button, all derived from a single one.
@immutable
final class ButtonPalette {
  const ButtonPalette({
    required this.fill,
    required this.content,
    required this.reached,
    required this.raised,
    required this.below,
    required this.danger,
    required this.belowDanger,
    required this.onDanger,
    required this.focusRing,
    required this.light,
  });

  factory ButtonPalette.of(
    BuildContext context, {
    required ButtonStrength strength,
    required Color? color,
    required bool available,
    Color? on,
  }) {
    final colors = context.colors;
    final dark = context.isDarkMode;
    final solid = strength == ButtonStrength.solid;
    final neutral = color == null && !solid;
    final base = color ?? (solid ? colors.brand : colors.contentPrimary);
    final surface = on ?? colors.surface;
    // Something already tinted takes more ink to stand out on.
    final more = surface == colors.surface ? 0.0 : 0.06;

    Color tint(double amount) =>
        Color.alphaBlend(base.withValues(alpha: amount), surface);
    final soft = tint(
      neutral ? (dark ? 0.10 : 0.08) + more : (dark ? 0.20 : 0.14),
    );
    final fill = switch (strength) {
      ButtonStrength.solid => base,
      ButtonStrength.soft => soft,
      ButtonStrength.plain => soft.withValues(alpha: 0),
    };
    // A raised button barely changes, so the light at the pointer stands out.
    final raised = solid
        ? base
        : tint(neutral ? (dark ? 0.13 : 0.10) + more : (dark ? 0.24 : 0.17));
    final below = solid
        ? Color.lerp(base, Colors.black, 0.45)!
        : neutral
        ? tint(dark ? 0.42 : 0.34)
        : Color.lerp(base, Colors.black, dark ? 0.25 : 0.1)!;
    // Ink of the button's own hue instead of plain black or white. Without a
    // hue it is the ink of the text around it, as long as that can be read.
    final content = base.readableOn(
      solid ? base : raised,
      contrast: solid
          ? 4.8
          : neutral
          ? 3
          : 6,
    );
    final belowDanger = Color.lerp(colors.danger, Colors.black, 0.45)!;
    if (!available) {
      final faint = colors.contentPrimary;
      return ButtonPalette(
        fill: strength == ButtonStrength.plain
            ? fill
            : faint.withValues(alpha: 0.05),
        content: faint.withValues(alpha: 0.38),
        reached: faint.withValues(alpha: 0.05),
        raised: faint.withValues(alpha: 0.05),
        below: faint.withValues(alpha: 0),
        danger: colors.danger,
        belowDanger: belowDanger,
        onDanger: colors.danger.readableOn(colors.danger, contrast: 4.8),
        focusRing: colors.focusRing,
        light: Colors.transparent,
      );
    }
    return ButtonPalette(
      fill: fill,
      content: content,
      reached: solid ? base : soft,
      raised: raised,
      below: below,
      danger: colors.danger,
      belowDanger: belowDanger,
      onDanger: colors.danger.readableOn(colors.danger, contrast: 4.8),
      focusRing: colors.focusRing,
      light: solid
          // Light behind light ink would wash the label out.
          ? Colors.white.withValues(
              alpha: content.computeLuminance() > base.computeLuminance()
                  ? 0.24
                  : 0.4,
            )
          : neutral
          ? Shine.neutral(context)
          : base.withValues(alpha: dark ? 0.38 : 0.2),
    );
  }

  /// The button at rest.
  final Color fill;

  /// Its label and icon.
  final Color content;

  /// A plain button once a person reached it.
  final Color reached;

  /// The button while it is off its base, and that base.
  final Color raised;
  final Color below;

  final Color danger;
  final Color belowDanger;
  final Color onDanger;
  final Color focusRing;

  /// The light that follows the pointer, as strong as it gets.
  final Color light;
}
