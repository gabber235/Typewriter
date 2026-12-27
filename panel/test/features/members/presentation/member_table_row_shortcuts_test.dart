import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _member = member("Grace", joinedAt: DateTime.utc(2024));
final _other = member("Linus", joinedAt: DateTime.utc(2025));

void main() {
  for (final (key, primary, invoked) in [
    (LogicalKeyboardKey.space, false, "toggle"),
    (LogicalKeyboardKey.keyA, true, "select all"),
    (LogicalKeyboardKey.escape, false, "clear"),
    (LogicalKeyboardKey.delete, false, "remove selection"),
  ]) {
    testWidgets("${keyName(key, primary: primary)} on a selected "
        "member row invokes $invoked", (tester) async {
      final row = await tester.pumpMemberRow(_member, selected: true);

      await row.press(key, primary: primary);

      expect(row.invoked, [invoked]);
    });
  }

  testWidgets("Delete on an unselected member row removes that member", (
    tester,
  ) async {
    final row = await tester.pumpMemberRow(_member, selected: false);

    await row.press(LogicalKeyboardKey.delete);

    expect(row.invoked, ["remove"]);
  });

  group("on the members page", () {
    Future<PanelDriver> pumpMembers(WidgetTester tester) => tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipService(members: [_member, _other]),
    ], at: membersPage());

    Future<void> focusRow(WidgetTester tester, String name) async {
      Focus.of(tester.element(find.text(name))).requestFocus();
      await tester.pump();
    }

    testWidgets("Delete removes a member once it was held, not at a press", (
      tester,
    ) async {
      final panel = await pumpMembers(tester);
      await focusRow(tester, "Grace");

      await panel.press(LogicalKeyboardKey.delete);
      expect(find.text("Grace"), findsOneWidget);

      await tester.holdKey(LogicalKeyboardKey.delete);
      await panel.eventually(() => expect(find.text("Grace"), findsNothing));
      expect(find.text("Linus"), findsOneWidget);
    });

    testWidgets("holding Delete on a selected row removes the selection", (
      tester,
    ) async {
      final panel = await pumpMembers(tester);
      for (final name in ["Grace", "Linus"]) {
        await focusRow(tester, name);
        await panel.press(LogicalKeyboardKey.space);
      }

      await tester.holdKey(LogicalKeyboardKey.delete);

      await panel.eventually(() {
        expect(find.text("Grace"), findsNothing);
        expect(find.text("Linus"), findsNothing);
      });
    });
  });
}
