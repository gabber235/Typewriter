import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final trait = membership(
    members: [
      for (final name in ["Grace", "Hedy", "Radia"])
        skir.OrganizationMember(
          userId: skir.recordId("user:${name.toLowerCase()}"),
          name: name,
          email: "${name.toLowerCase()}@typewriter.test",
          avatarUrl: null,
          roles: const [],
          joinedAt: DateTime.utc(2025),
        ),
    ],
    joinCodes: [
      joinCode("village", roles: [skir.recordId("organization_role:editor")]),
      joinCode("market"),
      joinCode("harbor"),
    ],
  );

  for (final isDark in [false, true]) {
    final theme = isDark ? "dark" : "light";
    for (final (name, location, removal) in [
      ("member", membersPage(), "Remove"),
      ("join code", membersPage(const JoinCodesRoute()), "Revoke All"),
    ]) {
      testWidgets("each $theme $name row rounds its focus and selection", (
        tester,
      ) async {
        final panel = await tester.pumpPanel([
          signedIn(ada, organization: acme),
          trait,
          if (isDark) dark,
        ], at: location);
        final context = tester.element(find.byType(Table));
        final colors = context.colors;
        final table = tester.renderObject<RenderTable>(find.byType(Table));

        /// The highlight of the row at [index], below the header.
        RRect highlight(int index) {
          final row = table.getRowBox(index + 1);
          return context.shapes.mediumBorderRadius.toRRect(
            Rect.fromLTRB(row.left, row.top + 1, row.right, row.bottom - 2),
          );
        }

        /// The fill may end below an opaque focus outline, but never inside it.
        PaintPattern filled(int index) => paints
          ..something(
            (method, arguments) =>
                method == #drawRRect &&
                [
                  for (final inset in [0.0, 1.0])
                    highlight(index).outerRect.deflate(inset),
                ].contains((arguments[0] as RRect).outerRect) &&
                (arguments[0] as RRect).tlRadius ==
                    context.shapes.mediumRadius &&
                isSameColorAs(colors.selectionContainer)
                    .matches((arguments[1] as Paint).color, {}),
          );
        PaintPattern ringed(int index) => paints
          ..something(
            (method, arguments) =>
                method == #drawDRRect &&
                arguments[0] == highlight(index) &&
                arguments[1] == highlight(index).deflate(2) &&
                isSameColorAs(colors.focusRing)
                    .matches((arguments[2] as Paint).color, {}),
          );
        void expectRows({
          Set<int> focused = const {},
          Set<int> selected = const {},
        }) {
          for (var index = 0; index < 3; index++) {
            expect(
              table,
              focused.contains(index) ? ringed(index) : isNot(ringed(index)),
              reason: "focus of row $index",
            );
            expect(
              table,
              selected.contains(index) ? filled(index) : isNot(filled(index)),
              reason: "selection of row $index",
            );
          }
        }

        final unselected = tester.getRect(find.byType(Table));
        final rows = [for (var row = 0; row < 4; row++) table.getRowBox(row)];
        expectRows();
        expect(highlight(1).top - highlight(0).bottom, closeTo(3, 0.001));

        for (final row in [0, 1, 2]) {
          for (
            var tab = 0;
            tab < 40 && !(ringed(row) as Matcher).matches(table, {});
            tab++
          ) {
            await panel.press(LogicalKeyboardKey.tab);
          }
          expectRows(
            focused: {row},
            selected: {for (var i = 0; i < row; i++) i},
          );

          await panel.press(LogicalKeyboardKey.space);
          expectRows(
            focused: {row},
            selected: {for (var i = 0; i <= row; i++) i},
          );
        }
        expect(tester.getSize(find.byType(Table)), unselected.size);
        expect([for (var row = 0; row < 4; row++) table.getRowBox(row)], rows);
        expect(
          tester.widget<Button>(find.widgetWithText(Button, removal)).color,
          colors.danger,
        );

        FocusManager.instance.primaryFocus?.unfocus();
        await panel.settle();
        expectRows(selected: {0, 1, 2});
      });
    }

    for (final (name, location, label) in [
      ("member removal", membersPage(), "Remove member"),
      (
        "join code revocation",
        membersPage(const JoinCodesRoute()),
        "Revoke join code",
      ),
    ]) {
      testWidgets("each $theme $name icon reads as dangerous", (tester) async {
        await tester.pumpPanel([
          signedIn(ada, organization: acme),
          trait,
          if (isDark) dark,
        ], at: location);

        final removals = tester
            .widgetList<Button>(
              find.ancestor(
                of: find.bySemanticsLabel(label),
                matching: find.byType(Button),
              ),
            )
            .toList();
        expect(removals, hasLength(3));
        expect(
          removals.map((button) => button.color),
          everyElement(tester.element(find.byType(Table)).colors.danger),
        );
      });
    }

    testWidgets("the $theme Auto-accept badge reads well on its tint", (
      tester,
    ) async {
      await tester.pumpPanel([
        signedIn(ada, organization: acme),
        trait,
        if (isDark) dark,
      ], at: membersPage(const JoinCodesRoute()));

      final color = tester.paragraphOf("Auto-accept").text.style!.color!;
      final icon = tester.widget<Icon>(find.byIcon(Icons.flash_on_rounded));
      expect(color, isDark ? const Color(0xFF70C6FF) : const Color(0xFF0067AC));
      expect(icon.color, color);
      expect(
        wcagContrast(
          color,
          paintedBackgroundBehind(tester.paragraphOf("Auto-accept")),
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
