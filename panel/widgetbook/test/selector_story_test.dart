import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/selectables/presentation/selector.stories.dart";

import "support/colors.dart";
import "support/stories.dart";

void main() {
  testWidgets("clicking a card selects it and replaces the selection", (
    tester,
  ) async {
    final panel = await tester.pumpStory(selectableUseCase);
    final mayor = panel.item("Meet The Mayor");
    final market = panel.item("Village Market");

    await mayor.select();
    expect(mayor.isMarkedSelected, isTrue);

    await market.select();
    expect(market.isMarkedSelected, isTrue);
    expect(mayor.isMarkedSelected, isFalse);
  });

  testWidgets("the add button adds a selectable card", (tester) async {
    final panel = await tester.pumpStory(selectableUseCase);

    await panel.tapOn(find.byIcon(Icons.add));

    expect(panel.shows("Page 4"), isTrue);
  });

  for (final dark in [false, true]) {
    testWidgets("a ${dark ? "dark" : "light"} card keeps its content readable "
        "in every state", (tester) async {
      const name = "Village Market";
      final panel = await tester.pumpStory(selectableUseCase, dark: dark);
      final backgrounds = <Color>{};
      Future<void> check(String state, {required bool selected}) async {
        await tester.runStory();
        final label = find.text(name);
        final context = tester.element(label);
        final background = Surface.colorOf(context);
        backgrounds.add(background);
        final icon = find.descendant(
          of: find.ancestor(of: label, matching: find.byType(Column)).first,
          matching: find.byType(Icon),
        );
        final foreground = tester.paragraphOf(name).text.style!.color!;
        final card = find
            .ancestor(of: label, matching: find.byType(Container))
            .first;
        final decoration =
            tester.widget<Container>(card).decoration! as BoxDecoration;
        // The focus shadow must not show through the label's background.
        if (decoration.boxShadow != null) {
          expect(decoration.color, isSameColorAs(background), reason: state);
        }
        final border = decoration.border!.top;
        expect(border.width, 2, reason: state);
        expect(
          border.color,
          selected
              ? isSameColorAs(foreground)
              : isA<Color>().having((color) => color.a, "opacity", 0),
          reason: state,
        );
        expect(
          tester.widget<Icon>(icon).icon,
          selected ? Icons.check_circle : Icons.circle_outlined,
          reason: state,
        );
        for (final color in [
          foreground,
          IconTheme.of(tester.element(icon)).color!,
        ]) {
          expect(color, hasHueOf(Colors.teal), reason: state);
          expect(
            wcagContrast(color, background),
            greaterThanOrEqualTo(4.5),
            reason: state,
          );
        }
        for (final fade in tester.widgetList<AnimatedOpacity>(
          find.ancestor(of: label, matching: find.byType(AnimatedOpacity)),
        )) {
          expect(fade.opacity, 1, reason: state);
        }
      }

      await check("idle", selected: false);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text(name)));
      await check("hovered", selected: false);
      await panel.item(name).select();
      await check("selected and focused", selected: true);
      await mouse.moveTo(Offset.zero);
      FocusManager.instance.primaryFocus?.unfocus();
      await check("selected", selected: true);
      expect(backgrounds, hasLength(4));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
