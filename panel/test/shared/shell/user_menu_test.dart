import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the user menu switches the theme", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
    ], at: PanelLocation.component(const UserMenu()));
    Brightness brightness() =>
        Theme.of(tester.element(find.byType(UserMenu))).brightness;

    for (final (label, expected) in [
      ("Dark", Brightness.dark),
      ("Light", Brightness.light),
    ]) {
      await panel.tapOn(find.text(ada.name));
      await panel.menu.choose("Appearance");
      await panel.menu.choose(label);
      expect(brightness(), expected);
    }
  });

  testWidgets("the help menu holds everything a person looks for when stuck", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
    ], at: PanelLocation.component(const SidebarFooter()));

    await panel.tapOn(find.byType(HelpMenu));
    expect(panel.menu.entries, [
      "Documentation",
      "Support",
      "Keyboard shortcuts",
      "Copy support details",
    ]);
  });

  testWidgets("the help menu copies who and where the user is", (tester) async {
    final copied = tester.recordClipboard();
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);
    await panel.tapOn(find.byType(HelpMenu));
    await panel.menu.choose("Copy support details");

    expect(copied.single, contains("User: ${ada.id}"));
    expect(copied.single, contains("Organization: acme"));
    expect(copied.single, isNot(contains(ada.name)));
    expect(panel.shows("Support details copied"), isTrue);
  });

  testWidgets("the full user menu is as wide as its button", (tester) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada)],
      at: PanelLocation.component(
        const SizedBox(width: 280, child: UserMenu()),
      ),
    );
    await panel.tapOn(find.byType(UserMenu));

    final button = tester.getRect(find.byType(UserMenu));
    final entry = panel.menu.rectOf("Appearance");
    expect(entry.center.dx, moreOrLessEquals(button.center.dx));
    expect(entry.width, moreOrLessEquals(button.width, epsilon: 12));
  });

  testWidgets("the compact user button hugs the picture in a wide slot", (
    tester,
  ) async {
    await tester.pumpPanel(
      [signedIn(ada)],
      at: PanelLocation.component(
        const SizedBox(width: 120, child: UserMenu(compact: true)),
      ),
    );
    final button = tester.getRect(find.byType(Pressable));
    expect(button.width, button.height);
    expect(button.center, tester.getCenter(find.byType(CircleAvatar)));
  });
}
