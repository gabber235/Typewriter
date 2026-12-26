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

  testWidgets("Support and Documentation show once in every sidebar footer", (
    tester,
  ) async {
    for (final compact in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      final panel = await tester.pumpPanel([
        signedIn(ada),
      ], at: PanelLocation.component(FooterSidebarLinks(compact: compact)));
      await panel.tapOn(find.byType(UserMenu));

      expect(panel.menu.entries, [
        if (compact) ada.name,
        "Appearance",
        if (compact) ...["Support", "Documentation"],
        "Keyboard shortcuts",
        "Copy support details",
        "Sign out",
      ]);
      expect(find.text("Support"), findsOneWidget);
      expect(find.text("Documentation"), findsOneWidget);
    }
  });

  testWidgets("the user menu copies who and where the user is", (tester) async {
    final copied = tester.recordClipboard();
    final panel = await tester.pumpPanel([signedIn(ada, organization: acme)]);
    await panel.tapOn(find.byType(UserMenu));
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
    final entry = panel.menu.rectOf("Support");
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
    final button = tester.getRect(find.byType(InkWell));
    expect(button.width, button.height);
    expect(button.center, tester.getCenter(find.byType(CircleAvatar)));
  });
}
