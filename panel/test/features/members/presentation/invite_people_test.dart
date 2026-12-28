import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _writer = role("writer", name: "Writer");
final _guest = role("guest", name: "Guest", defaultRole: true);

void main() {
  Future<PanelDriver> open(
    WidgetTester tester, {
    List<Trait> more = const [],
  }) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipService(roles: [_writer, _guest]),
      ...more,
    ], at: peoplePage());
    await panel.tapOn(find.text("Invite people"));
    return panel;
  }

  Finder row(String text) =>
      find.descendant(of: find.byType(PeopleRow), matching: find.text(text));

  testWidgets("one press makes a link that asks first, works once and runs "
      "out, and copies it", (tester) async {
    final clipboard = tester.recordClipboard();
    final panel = await open(tester);

    await panel.tapOn(find.text("Copy invite link"));

    await panel.eventually(() => expect(clipboard, hasLength(1)));
    expect(clipboard.single, startsWith(joinCodeUrlPrefix));
    await panel.eventually(() => expect(row("Asks first"), findsOneWidget));
    expect(row("Works once"), findsOneWidget);
    final link = panel.container
        .read(organizationJoinCodesProvider)
        .requireValue
        .single;
    expect(link.expiresAt!.difference(link.createdAt), const Duration(days: 7));
    await panel.eventually(
      () => expect(find.text("Whoever opens the link"), findsNothing),
    );
  });

  testWidgets("a link can let people in at once, more often and for good", (
    tester,
  ) async {
    tester.recordClipboard();
    final panel = await open(tester);

    await panel.tapOn(find.text("Is let in"));
    await panel.tapOn(find.widgetWithText(ToggleChip, "Writer"));
    await panel.tapOn(find.text("More often"));
    await panel.tapOn(find.text("Always"));
    await panel.tapOn(find.text("Copy invite link"));

    await panel.eventually(
      () => expect(row("Lets someone in as Writer and Guest"), findsOneWidget),
    );
    expect(row("Works more often"), findsOneWidget);
    final link = panel.container
        .read(organizationJoinCodesProvider)
        .requireValue
        .single;
    expect(link.expiresAt, isNull);
    await panel.settle();
  });

  testWidgets("a link that could not be copied is not made twice", (
    tester,
  ) async {
    var refuses = true;
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method != "Clipboard.setData") return null;
        if (refuses) throw PlatformException(code: "refused");
        copied.add((call.arguments as Map)["text"] as String);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final panel = await open(tester);

    await panel.tapOn(find.text("Copy invite link"));
    await panel.eventually(
      () => expect(
        find.textContaining("The link is made but not copied"),
        findsOneWidget,
      ),
    );

    refuses = false;
    await tester.pump(const Duration(seconds: 6));
    await panel.tapOn(find.text("Copy invite link"));
    await panel.eventually(() => expect(copied, hasLength(1)));
    expect(row("Asks first"), findsOneWidget);
    await panel.settle();
  });

  testWidgets("the key for something new opens the card and Escape closes it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipService(roles: [_guest], members: [member("Ken")]),
    ], at: peoplePage());
    await panel.tapOn(row("Ken"));

    await panel.press(LogicalKeyboardKey.keyN);
    expect(find.text("Whoever opens the link"), findsOneWidget);

    await panel.press(LogicalKeyboardKey.escape);
    await panel.eventually(
      () => expect(find.text("Whoever opens the link"), findsNothing),
    );
  });

  testWidgets("a phone opens the card in a sheet", (tester) async {
    final panel = await open(tester, more: [window(const Size(390, 844))]);

    expect(find.text("Whoever opens the link"), findsOneWidget);
    expect(tester.takeException(), isNull);
    await panel.settle();
  });
}
