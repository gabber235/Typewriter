import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  // Loaded before any test, since a font arriving during one schedules a frame.
  setUpAll(
    () =>
        (FontLoader("IBMPlexSans")..addFont(
              rootBundle.load(
                "assets/fonts/IBM_Plex_Sans/"
                "IBMPlexSans-VariableFont_wdth,wght.ttf",
              ),
            ))
            .load(),
  );

  final admin = role("admin", name: "Admin", color: Colors.blue);

  Widget dropdown() => MultiselectDropdown<skir.OrganizationRole>(
    dropdownMenuEntries: [DropdownMenuEntry(value: admin, label: admin.name)],
    selectedItems: [admin],
    itemBuilder: (role) =>
        SmallChip(label: role.name, color: role.displayColor, onDelete: () {}),
  );

  final chips = <String, (Widget, String label, Type shape)>{
    "a plain chip": (const Chip(label: Text("Admin")), "Admin", Material),
    "a role in a field": (dropdown(), "Admin", DecoratedBox),
    "a compact role": (
      RoleMultiselectChips(
        availableRoles: [admin],
        selectedRoles: [admin],
        onRolesChanged: (_) {},
      ),
      "Admin",
      Material,
    ),
    "the selection count": (
      SelectedChip(selectedCount: 3, onClearSelection: () {}),
      "3 selected",
      Material,
    ),
    "a duration preset": (
      PresetChip(label: "1 Day", isSelected: true, onTap: () {}),
      "1 Day",
      DecoratedBox,
    ),
  };

  for (final MapEntry(key: name, value: (chip, label, shape))
      in chips.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets("$name centers its capitals at text scale $scale", (
        tester,
      ) async {
        await tester._showAt(scale, chip);

        final paragraph = tester.paragraphOf(label);
        final style = paragraph.text.style!;
        expect(style.fontFamily, "IBMPlexSans");
        expect(style.fontSize, 13);

        final surface = _globalRect(
          tester.renderObject<RenderBox>(
            find
                .ancestor(of: find.text(label), matching: find.byType(shape))
                .first,
          ),
        );
        // Flutter rounds a line's ascent and descent to whole pixels, which
        // leaves the capitals a fraction of a pixel off.
        expect(
          _capitalCenter(paragraph),
          moreOrLessEquals(surface.center.dy, epsilon: 0.3),
        );
      });
    }
  }

  testWidgets("a role in a field grows once with the text scale", (
    tester,
  ) async {
    await tester._showAt(1, dropdown());
    final normal = _globalRect(tester.paragraphOf("Admin"));
    await tester._showAt(2, dropdown());
    final large = _globalRect(tester.paragraphOf("Admin"));

    expect(large.height / normal.height, closeTo(2, 0.05));
    expect(large.width / normal.width, closeTo(2, 0.05));
  });
}

extension on WidgetTester {
  Future<void> _showAt(double scale, Widget child) => showComponent(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: SizedBox(width: 500, child: Center(child: child)),
      ),
    ),
  );
}

/// Where [box] is on screen, including the scale an inline widget is drawn at.
Rect _globalRect(RenderBox box) => Rect.fromPoints(
  box.localToGlobal(Offset.zero),
  box.localToGlobal(box.size.bottomRight(Offset.zero)),
);

/// The middle of the capitals of [paragraph] on screen. The capital H of
/// IBM Plex Sans is 698 of 1000 units tall.
double _capitalCenter(RenderParagraph paragraph) {
  final baseline = paragraph.getDryBaseline(
    paragraph.constraints,
    TextBaseline.alphabetic,
  )!;
  final capitalHeight = 0.698 * paragraph.scaledFontSize;
  return paragraph.localToGlobal(Offset(0, baseline - capitalHeight / 2)).dy;
}
