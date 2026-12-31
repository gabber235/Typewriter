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
    await panel.eventually(
      () => expect(row("Lets one person ask to join"), findsOneWidget),
    );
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
    await panel.tapOn(find.text("Every time"));
    await panel.tapOn(find.text("Always"));
    await panel.tapOn(find.text("Copy invite link"));

    await panel.eventually(() => expect(row("Lets anyone in"), findsOneWidget));
    expect(row("Writer"), findsOneWidget);
    expect(row("Guest"), findsOneWidget);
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
    expect(row("Lets one person ask to join"), findsOneWidget);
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

  testWidgets("a link lasts any time a person writes, but not one that makes "
      "no sense", (tester) async {
    final clipboard = tester.recordClipboard();
    final panel = await open(tester);
    final field = find.descendant(
      of: find.byType(ValidatedTextField<Duration>),
      matching: find.byType(EditableText),
    );

    await tester.enterText(field, "1 minute");
    await panel.tapOn(find.text("Copy invite link"));
    await tester.pump(const Duration(seconds: 2));
    expect(clipboard, isEmpty);

    await tester.enterText(field, "2 months");
    await panel.settle();
    await panel.tapOn(find.text("Copy invite link"));
    await panel.eventually(() => expect(clipboard, hasLength(1)));
    final link = panel.container
        .read(organizationJoinCodesProvider)
        .requireValue
        .single;
    expect(
      link.expiresAt!.difference(link.createdAt),
      const Duration(days: 60),
    );
    await panel.settle();
  });

  testWidgets("a press makes a link last a day longer, and the card says until "
      "when", (tester) async {
    tester.recordClipboard();
    final panel = await open(tester);
    final before = find.textContaining("Until");
    expect(before, findsOneWidget);
    final until = tester.widget<Text>(before).data;

    await panel.tapOn(find.byTooltip("Increase duration"));

    expect(tester.widget<Text>(before).data, isNot(until));
    await panel.tapOn(find.text("Copy invite link"));
    await panel.eventually(() {
      final link = panel.container
          .read(organizationJoinCodesProvider)
          .requireValue
          .single;
      expect(
        link.expiresAt!.difference(link.createdAt),
        const Duration(days: 8),
      );
    });
    await panel.settle();
  });

  testWidgets("the new link has the keyboard and is selected once the card is "
      "gone, also at the end of a long page", (tester) async {
    tester.recordClipboard();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipService(
        roles: [_guest],
        members: [for (var index = 0; index < 40; index++) member("P$index")],
      ),
    ], at: peoplePage());
    await panel.tapOn(find.text("Invite people"));
    await panel.tapOn(find.text("Copy invite link"));

    await panel.eventually(() {
      final link = panel.container
          .read(organizationJoinCodesProvider)
          .requireValue
          .single;
      final id = InviteLinkIdentifier(link.code);
      expect(panel.container.read(selectionProvider), [id]);
      expect(SelectableScope.primaryFocusedId(), id);
    });
    await panel.settle();
    expect(row("Lets one person ask to join"), findsOneWidget);
  });

  testWidgets("Escape leaves the roles first and the card after that", (
    tester,
  ) async {
    final panel = await open(tester);
    await panel.tapOn(find.text("Is let in"));
    Focus.of(
      tester.element(
        find.descendant(
          of: find.byType(RoleChips),
          matching: find.text("Writer"),
        ),
      ),
    ).requestFocus();
    await panel.settle();

    await panel.press(LogicalKeyboardKey.escape);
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

  testWidgets("opening the changes that are not saved takes over from the "
      "card, and the keyboard stays there", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      membershipService(
        roles: [_guest],
        commandFailure: StateError("unreachable"),
      ),
    ], at: peoplePage());
    await panel.tapOn(find.text("Invite people"));
    await panel.tapOn(find.text("Copy invite link"));
    await panel.eventually(
      () => expect(find.text("1 not saved"), findsOneWidget),
    );

    await panel.unsaved.open("1 not saved");

    var moves = 0;
    void moved() => moves++;
    FocusManager.instance.addListener(moved);
    addTearDown(() => FocusManager.instance.removeListener(moved));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(moves, 0);
    expect(panel.unsaved.isOpen, isTrue);
    expect(find.text("Whoever opens the link"), findsNothing);
  });
}
