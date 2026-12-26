import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const icon = Icon(Icons.tips_and_updates);
  const text = Text("Notice");
  const teal = Color(0xFF009688);

  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";
    for (final (name, notice, fill, near) in [
      (
        "info",
        const Admonition.info(child: text),
        Colors.blue,
        isDark ? const Color(0xFF70C6FF) : const Color(0xFF006DB5),
      ),
      (
        "warning",
        const Admonition.warning(child: text),
        Colors.orange,
        isDark ? const Color(0xFFFFBC63) : const Color(0xFFA15800),
      ),
      (
        "success",
        const Admonition.success(child: text),
        Colors.green,
        isDark ? const Color(0xFF78DA9B) : const Color(0xFF267B42),
      ),
      (
        "danger",
        const Admonition.danger(child: text),
        Colors.redAccent,
        isDark ? const Color(0xFFFF8D92) : const Color(0xFFC32E3B),
      ),
      (
        "custom",
        const Admonition(color: teal, icon: icon, child: text),
        teal,
        isDark ? const Color(0xFF66E0C9) : const Color(0xFF007469),
      ),
    ]) {
      testWidgets("a $theme $name notice tints its text and icon alike", (
        tester,
      ) async {
        await tester.pumpPanel([
          if (isDark) dark,
        ], at: PanelLocation.component(notice));

        final shown = _Notice(tester);
        expect(shown.text, _isNear(near));
        expect(shown.icon, shown.text);
        expect(
          wcagContrast(shown.text, shown.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          shown.decoration.color,
          isSameColorAs(fill.withValues(alpha: 0.1)),
        );
        expect(shown.decoration.border?.top.color, isSameColorAs(fill));
      });
    }

    testWidgets("a $theme notice of any color is readable on any surface", (
      tester,
    ) async {
      final generator = Generator(97);
      for (var index = 0; index < 20; index++) {
        final color = Color(0xFF000000 | generator.integer(0x1000000));
        final surface = Color(0xFF000000 | generator.integer(0x1000000));
        await tester.pumpPanel(
          [if (isDark) dark],
          at: PanelLocation.component(
            Surface(
              color: surface,
              child: Admonition(
                key: ValueKey(index),
                color: color,
                icon: icon,
                child: text,
              ),
            ),
          ),
        );

        final shown = _Notice(tester);
        expect(
          wcagContrast(shown.text, shown.background),
          greaterThanOrEqualTo(4.5),
          reason: "$color on $surface (seed ${generator.seed})",
        );
      }
    });
  }
}

/// What a notice shows: its colors and the background they compose to.
class _Notice {
  _Notice(WidgetTester tester)
    : _context = tester.element(find.text("Notice")),
      decoration =
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: find.byType(SurfaceContainer),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration,
      text = tester.paragraphOf("Notice").text.style!.color!;

  final BuildContext _context;
  final BoxDecoration decoration;
  final Color text;

  Color get icon => IconTheme.of(_context).color!;
  Color get background => Surface.colorOf(_context);
}

/// Matches a color whose channels each differ by at most a barely visible step.
Matcher _isNear(Color expected) => isA<Color>()
    .having((color) => color.r, "red", closeTo(expected.r, 13 / 255))
    .having((color) => color.g, "green", closeTo(expected.g, 13 / 255))
    .having((color) => color.b, "blue", closeTo(expected.b, 13 / 255));
