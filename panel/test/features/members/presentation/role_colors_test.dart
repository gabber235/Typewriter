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
            child: MultiselectDropdown<skir.OrganizationRole>(
              dropdownMenuEntries: [
                for (final role in roles)
                  DropdownMenuEntry(value: role, label: role.name),
              ],
              selectedItems: roles,
              itemBuilder: (role) => SmallChip(
                label: role.name,
                color: role.displayColor,
                onDelete: () {},
              ),
            ),
          ),
        ),
      );
      final field = tester
          .widget<InputDecorator>(find.byType(InputDecorator))
          .decoration
          .fillColor!;

      for (final role in roles) {
        final chip = find.widgetWithText(SmallChip, role.name);
        final decoration =
            tester
                    .widget<Container>(
                      find.descendant(
                        of: chip,
                        matching: find.byType(Container),
                      ),
                    )
                    .decoration!
                as ShapeDecoration;
        final label = tester.paragraphOf(role.name).text.style!.color!;
        final remove = tester.widget<Icon>(
          find.descendant(of: chip, matching: find.byIcon(Icons.close)),
        );

        expect(
          decoration.color,
          isSameColorAs(role.displayColor.withValues(alpha: 0.15)),
        );
        expect(
          (decoration.shape as StadiumBorder).side.color,
          isSameColorAs(role.displayColor.withValues(alpha: 0.45)),
        );
        expect(remove.color, label);
        _expectReadable(
          label,
          role.displayColor,
          Color.alphaBlend(decoration.color!, field),
        );
      }

      final first = tester.getRect(find.byType(SmallChip).at(0));
      final second = tester.getRect(find.byType(SmallChip).at(1));
      expect(second.top, first.top);
      // Behind each chip the field keeps one hidden character for each letter of
      // the label and one for a bracket, as wide as its letter spacing.
      final hidden =
          tester
              .widget<EditableText>(find.byType(EditableText))
              .style
              .letterSpacing! *
          (roles.first.name.length + 1);
      expect(second.left - first.right, closeTo(hidden + 2, 0.01));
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
        final finder = find.widgetWithText(FilterChip, role.name);
        final chip = tester.widget<FilterChip>(finder);
        final material = tester.widget<PhysicalShape>(
          find
              .descendant(of: finder, matching: find.byType(PhysicalShape))
              .first,
        );
        final dot = (chip.avatar! as Container).decoration! as BoxDecoration;

        expect(chip.selected, isTrue);
        expect(chip.onSelected, role.assignable ? isNotNull : isNull);
        expect(dot.color, role.displayColor);
        expect(
          chip.selectedColor,
          isSameColorAs(role.displayColor.withValues(alpha: 0.2)),
        );
        _expectReadable(
          tester.paragraphOf(role.name).text.style!.color!,
          role.displayColor,
          Color.alphaBlend(chip.selectedColor!, material.color),
        );
      }
      final guest = find.widgetWithText(FilterChip, "Guest");
      expect(tester.widget<FilterChip>(guest).selected, isFalse);
      expect(
        tester.paragraphOf("Guest").text.style!.color,
        tester.element(guest).colors.contentPrimary,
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
