import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final roles = [
    for (final (index, color) in sampleColors.indexed)
      role("role$index", name: "Role $index", color: color),
  ];

  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";

    testWidgets("$theme compact roles read well while selected", (
      tester,
    ) async {
      final protected = role(
        "owner",
        name: "Owner",
        color: sampleColors.first,
        assignable: false,
      );
      final unselected = role("guest", name: "Guest", color: sampleColors.last);
      await tester.pumpPanel(
        [if (isDark) dark],
        at: PanelLocation.component(
          RoleChips(
            roles: [...roles, protected, unselected],
            held: (role) => role == unselected ? RoleHeld.none : RoleHeld.all,
            locked: (role) => role.assignable ? null : "Stays",
            onChanged: (_, {required holds}) {},
          ),
        ),
      );

      for (final role in [...roles, protected]) {
        final chip = tester.widget<ToggleChip>(
          find.widgetWithText(ToggleChip, role.name),
        );
        expect(chip.selected, isTrue);
        expect(chip.onChanged, role.assignable ? isNotNull : isNull);
        final surface = Surface.colorOf(
          tester.element(find.widgetWithText(ToggleChip, role.name)),
        );
        expect(
          wcagContrast(
            tester.paragraphOf(role.name).text.style!.color!,
            Color.alphaBlend(
              role.displayColor.withValues(alpha: 0.26),
              surface,
            ),
          ),
          greaterThanOrEqualTo(4.5),
          reason: role.name,
        );
      }
      expect(
        tester
            .widget<ToggleChip>(find.widgetWithText(ToggleChip, "Guest"))
            .selected,
        isFalse,
      );
    });
  }
}
