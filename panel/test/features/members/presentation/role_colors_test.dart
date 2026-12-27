import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final roles = [
    for (final (index, color) in sampleColors.indexed)
      role("role$index", name: "Role $index", color: color),
  ];

  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";

    testWidgets("$theme role chips in the field read well in their own hue", (
      tester,
    ) async {
      await tester.pumpPanel(
        [if (isDark) dark],
        at: PanelLocation.component(
          SizedBox(
            width: 500,
            child: MultiDropdown<skir.OrganizationRole>(
              choices: [
                for (final role in roles)
                  Choice(
                    value: role,
                    label: role.name,
                    color: role.displayColor,
                  ),
              ],
              selected: roles,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      for (final role in roles) {
        final chip = find.widgetWithText(PickedChip, role.name);
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: chip,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        _expectReadable(
          tester.paragraphOf(role.name).text.style!.color!,
          role.displayColor,
          decoration.color!,
        );
      }
    });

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
          RoleMultiselectChips(
            availableRoles: [...roles, protected, unselected],
            selectedRoles: [...roles, protected],
            onRolesChanged: (_) {},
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

/// Expects [text] to be [identity], moved only as far as [background] needs.
void _expectReadable(Color text, Color identity, Color background) {
  expect(
    wcagContrast(text, background),
    greaterThanOrEqualTo(4.7),
    reason: "$identity on $background",
  );
  expect(text, identity.readableOn(background, contrast: 4.7));
}
