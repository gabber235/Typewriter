import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/ui/components/surface.stories.dart";

import "support/colors.dart";
import "support/stories.dart";

void main() {
  for (final dark in [false, true]) {
    testWidgets("each ${dark ? "dark" : "light"} tile tints its surface with "
        "its own hue under readable text", (tester) async {
      await tester.pumpStory(surfaceUseCase, dark: dark);

      for (final (kind, title, icon, color) in const [
        ("Book", "The Lost Village", Icons.book, Color(0xff3f51b5)),
        ("Tag", "Main story", Icons.label, Color(0xff009688)),
        ("Page", "Arrival", Icons.description, Color(0xffffdd66)),
      ]) {
        final tile = find
            .ancestor(of: find.text(title), matching: find.byType(ColoredBox))
            .first;
        final fill = Color.alphaBlend(
          color.withValues(alpha: dark ? 0.19 : 0.12),
          Surface.colorOf(tester.element(tile)),
        );
        expect(tester.widget<ColoredBox>(tile).color, isSameColorAs(fill));
        expect(Surface.colorOf(tester.element(find.text(kind))), fill);
        final bounds = tester.getRect(tile);
        expect(
          bounds.bottom - tester.getRect(find.text(kind)).bottom,
          tester.element(tile).spacing.space4,
        );
        for (final (name, foreground) in [
          (kind, tester.paragraphOf(kind).text.style!.color!),
          (title, tester.paragraphOf(title).text.style!.color!),
          (
            "$title icon",
            IconTheme.of(tester.element(find.byIcon(icon))).color!,
          ),
        ]) {
          expect(
            wcagContrast(foreground, fill),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
          expect(foreground, hasHueOf(color), reason: name);
        }
      }
    });
  }
}
