import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      late ThemeData theme;
      setUp(() => theme = buildTheme(brightness));

      test("semantic colors meet WCAG contrast", () {
        final c = theme.colors;
        final pairs = [
          (c.brand, c.onBrand),
          (c.brandContainer, c.onBrandContainer),
          (c.accent, c.onAccent),
          (c.accentContainer, c.onAccentContainer),
          (c.info, c.onInfo),
          (c.success, c.onSuccess),
          (c.warning, c.onWarning),
          (c.danger, c.onDanger),
          (c.online, c.onOnline),
          (c.offline, c.onOffline),
        ];
        for (final (background, foreground) in pairs) {
          expect(
            wcagContrast(background, foreground),
            greaterThanOrEqualTo(4.5),
          );
        }
      });

      test("the accent is teal and stays distinct from the warning", () {
        final c = theme.colors;
        expect(c.accent, isSameColorAs(const Color(0xFF00B8A0)));
        expect(c.warning, isSameColorAs(const Color(0xFFFF9800)));

        final material = theme.colorScheme;
        expect(
          (
            material.secondary,
            material.onSecondary,
            material.secondaryContainer,
            material.onSecondaryContainer,
          ),
          (c.accent, c.onAccent, c.accentContainer, c.onAccentContainer),
        );
      });

      test("text and outlined actions stay readable without a fill", () {
        const brand = Color(0xFF009FFF);
        final action = switch (brightness) {
          Brightness.light => const Color(0xFF0067AC),
          Brightness.dark => brand,
        };
        final text = theme.textButtonTheme.style!;
        final outlined = theme.outlinedButtonTheme.style!;
        const enabled = <WidgetState>{};
        const disabled = {WidgetState.disabled};

        for (final style in [text, outlined]) {
          expect(style.foregroundColor!.resolve(enabled), action);
          expect(
            style.foregroundColor!.resolve(disabled),
            theme.colors.contentDisabled,
          );
          expect(
            style.overlayColor!.resolve({WidgetState.hovered}),
            brand.withValues(
              alpha: theme.extension<TypewriterStateTokens>()!.hoverOpacity,
            ),
          );
        }
        expect(outlined.side!.resolve(enabled)!.color, action);
        expect(
          outlined.side!.resolve(disabled)!.color,
          brand.withValues(
            alpha: theme
                .extension<TypewriterStateTokens>()!
                .disabledContainerOpacity,
          ),
        );
        for (final style in [
          theme.filledButtonTheme.style!,
          theme.elevatedButtonTheme.style!,
        ]) {
          expect(style.backgroundColor!.resolve(enabled), brand);
        }
      });

      test("feedback text stays readable on a notice of its own color", () {
        final c = theme.colors;
        final (info, warning, success) = switch (brightness) {
          Brightness.light => (
            const Color(0xFF006DB5),
            const Color(0xFFA15800),
            const Color(0xFF267B42),
          ),
          Brightness.dark => (
            const Color(0xFF70C6FF),
            const Color(0xFFFFBC63),
            const Color(0xFF78DA9B),
          ),
        };
        expect(
          (c.contentInfo, c.contentWarning, c.contentSuccess),
          (info, warning, success),
        );
        for (final (fill, text) in [
          (c.info, info),
          (c.warning, warning),
          (c.success, success),
        ]) {
          final notice = Color.alphaBlend(
            fill.withValues(alpha: 0.1),
            c.canvas,
          );
          expect(wcagContrast(notice, text), greaterThanOrEqualTo(4.5));
        }
      });

      test("the focus ring is blue and stays apart from ordinary borders", () {
        final ring = switch (brightness) {
          Brightness.light => const Color(0xFF0067AC),
          Brightness.dark => const Color(0xFF70C6FF),
        };
        expect(theme.colors.focusRing, ring);
        expect(theme.extension<TypewriterStateTokens>()!.focusRing, ring);
        expect(theme.colors.border, isNot(ring));
      });

      test("helper text dims only while its field is disabled", () {
        final helper = theme.inputDecorationTheme.helperStyle;
        Color? shown(Set<WidgetState> states) =>
            WidgetStateProperty.resolveAs(helper, states)?.color;

        expect(shown({}), theme.colors.contentHelper);
        expect(shown({WidgetState.focused}), theme.colors.contentHelper);
        expect(shown({WidgetState.disabled}), theme.colors.contentDisabled);
      });

      test("helper text sits between secondary and disabled text", () {
        final c = theme.colors;
        expect(
          c.contentHelper,
          brightness == Brightness.light
              ? const Color(0xFF6B6F78)
              : const Color(0xFF898E97),
        );
        double contrast(Color text) =>
            wcagContrast(Color.alphaBlend(text, c.canvas), c.canvas);
        expect(contrast(c.contentHelper), greaterThanOrEqualTo(4.5));
        expect(
          contrast(c.contentHelper),
          lessThan(contrast(c.contentSecondary)),
        );
        expect(
          contrast(c.contentHelper),
          greaterThan(contrast(c.contentDisabled)),
        );
      });

      test("state precedence and disabled behavior are stable", () {
        final states = theme.extension<TypewriterStateTokens>()!;
        final color = theme.colors.brand;
        expect(
          states.layer(color, {WidgetState.disabled, WidgetState.pressed}),
          isNull,
        );
        expect(
          states.layer(color, {WidgetState.pressed, WidgetState.focused}),
          color.withValues(alpha: states.pressedOpacity),
        );
        expect(
          states.layer(color, {WidgetState.dragged, WidgetState.focused}),
          color.withValues(alpha: states.draggedOpacity),
        );
        expect(
          states.layer(color, {WidgetState.focused, WidgetState.hovered}),
          states.focusRing.withValues(alpha: states.focusOpacity),
        );
      });
    });
  }
}
