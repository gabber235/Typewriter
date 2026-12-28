import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a user who creates an organization lands in it, by keyboard "
      "alone", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );

    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.field("Name").type("night market");
    await tester.testTextInput.receiveAction(TextInputAction.done);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/night_market")),
    );
    await panel.settle();
  });

  testWidgets("a user with many organizations sees the card of a new one while "
      "they name it", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(
        FakeUserService(
          organizations: [
            for (var number = 0; number < 9; number++)
              organization("guild_$number"),
          ],
        ),
      ),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );

    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.field("Name").type("night market");

    expect(find.text("Night Market"), findsOneWidget);
    await panel.settle();
  });

  group("a creation that gets no answer", () {
    const unsure =
        "No answer came. Look whether Night Market is there before you create "
        "it again.";

    /// Types a name and presses Create while nothing answers.
    Future<({PanelDriver panel, Completer<Uint8List> answer})> create(
      WidgetTester tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
        userService(FakeUserService()),
      ]);
      final answers = panel.world.nats.holdRequests(
        skir.CreateOrganizationRequest.defaultInstance
            .operation(userId: ada.id)
            .subject,
      );
      await panel.eventually(
        () => expect(panel.shows("New organization"), isTrue),
      );
      await panel.press(LogicalKeyboardKey.keyN);
      await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
      await panel.field("Name").type("night market");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await panel.eventually(() => expect(answers, hasLength(1)));
      return (panel: panel, answer: answers.single);
    }

    testWidgets("is told at the button only, and does not hold them there", (
      tester,
    ) async {
      final (:panel, :answer) = await create(tester);

      answer.completeError(Exception("connection reset"));
      await panel.eventually(() => expect(find.text(unsure), findsOne));

      final container = panel.world.container;
      expect(container.read(localWorkProvider).submissions, isEmpty);
      expect(container.read(noticesProvider), isEmpty);
      expect(container.read(localWorkProvider).blocksNavigation, isFalse);
      await panel.activateWithScreenReader("Back");
      await panel.eventually(() => expect(panel.field("Name").exists, isFalse));
    });

    testWidgets("is told in a notice when they went back before", (
      tester,
    ) async {
      final (:panel, :answer) = await create(tester);
      await panel.activateWithScreenReader("Back", settle: false);
      await panel.eventually(() => expect(panel.field("Name").exists, isFalse));

      answer.completeError(Exception("connection reset"));
      await panel.eventually(
        () => expect(
          panel.world.container.read(noticesProvider).map((it) => it.message),
          [unsure],
        ),
      );
    });
  });

  testWidgets("a name that is too short cannot be created", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );

    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.field("Name").type("ab");

    expect(panel.shows("One more letter."), isTrue);
    expect(semanticsButton("Create").isEnabled, isFalse);
  });

  testWidgets("nothing moves while the help below the name changes", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );
    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.settle();
    final create = tester.getRect(find.text("Create"));

    for (final name in ["n", "ni", "night", "night_"]) {
      await panel.field("Name").type(name);
      await panel.settle();
      expect(tester.getRect(find.text("Create")), create, reason: name);
    }
  });

  testWidgets("the form waits for the name, whatever a person came with", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );
    await panel.tapOn(find.text("New organization"));
    await panel.settle();

    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      "Name of the organization",
    );
  });

  group("a picture of their own", () {
    Future<PanelDriver> pumpWith(
      WidgetTester tester,
      List<Trait> traits, {
      FakeUserService? service,
    }) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
        userService(service ?? FakeUserService()),
        ...traits,
      ]);
      await panel.eventually(
        () => expect(panel.shows("New organization"), isTrue),
      );
      await panel.press(LogicalKeyboardKey.keyN);
      await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
      return panel;
    }

    /// The engine reads and draws pictures outside of the test's time.
    Future<void> until(WidgetTester tester, bool Function() happened) async {
      for (var turn = 0; turn < 100 && !happened(); turn++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(happened(), isTrue);
    }

    /// What macOS and the browser say about a file from another program.
    Future<void> system(WidgetTester tester, String event, Object? told) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          "desktop_drop",
          const StandardMethodCodec().encodeMethodCall(MethodCall(event, told)),
          (_) {},
        );

    testWidgets("is only offered where it can be stored", (tester) async {
      final panel = await pumpWith(tester, const []);

      expect(panel.shows("Draw another"), isTrue);
      expect(panel.shows("Choose a picture"), isFalse);
    });

    testWidgets("that is no picture is refused with its reason", (
      tester,
    ) async {
      final pictures = _Pictures("notes.txt", utf8.encode("Hello"));
      final panel = await pumpWith(tester, [ownPicturesFrom(pictures)]);

      await panel.tapOn(find.text("Choose a picture"));

      await panel.eventually(
        () => expect(
          panel.shows(
            "notes.txt is not a picture we can read. Use a PNG, JPG, WebP or "
            "GIF.",
          ),
          isTrue,
        ),
      );
      expect(panel.shows("Draw another"), isTrue);
    });

    testWidgets("is dropped anywhere on the window, which says so first", (
      tester,
    ) async {
      final panel = await pumpWith(tester, [
        ownPicturesFrom(_Pictures("none", const [])),
      ]);

      await system(tester, "entered", [30.0, 40.0]);
      await panel.eventually(
        () => expect(panel.shows("Let go to use it"), isTrue),
      );
      await system(tester, "exited", [30.0, 40.0]);
      await panel.eventually(
        () => expect(panel.shows("Add your own icon"), isTrue),
      );

      await system(tester, "entered", [30.0, 40.0]);
      await system(tester, "performOperation", [
        "test/features/organizations/application/pictures/two.png",
      ]);
      await until(tester, () => panel.shows("Choose another"));
      await panel.settle();
      expect(panel.shows("Remove yours"), isTrue);
    });

    testWidgets("is stored with the organization, again after a failure", (
      tester,
    ) async {
      final service = FakeUserService();
      final pictures = _Pictures("logo.png", _onePixel)..failures = 1;
      final panel = await pumpWith(tester, [
        ownPicturesFrom(pictures),
      ], service: service);
      await panel.field("Name").type("night market");

      await tester.tap(find.text("Choose a picture"));
      await until(tester, () => panel.shows("Remove yours"));
      await panel.settle();
      await tester.tap(find.text("Create"));
      await until(
        tester,
        () => panel.shows(
          "Your picture did not upload. Try again, or remove it.",
        ),
      );
      await panel.settle();
      expect(service.organizations, isEmpty);

      await tester.tap(find.text("Create"));
      await until(tester, () => service.organizations.isNotEmpty);
      expect(service.organizations.single.logoUrl, pictures.address);
      await panel.settle();
    });
  });

  final names = {
    "": "Use letters, numbers and spaces.",
    "a": "Two more letters.",
    "ab": "One more letter.",
    "_abc": "Start with a letter or a number.",
    "abc_": "Now end with a letter or a number.",
    "abc": null,
    "night_market_2": null,
  };
  for (final MapEntry(key: name, value: needs) in names.entries) {
    test("an organization called \"$name\" needs ${needs ?? "nothing"}", () {
      expect(organizationNameNeeds(name), needs);
    });
  }
}

final _onePixel = base64Decode(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
);

/// Always chooses the same file, and stores under one [address].
final class _Pictures implements OwnPictures {
  _Pictures(this.name, List<int> bytes) : bytes = Uint8List.fromList(bytes);

  final String name;
  final Uint8List bytes;
  final address = "https://api.dicebear.com/own";
  int failures = 0;

  @override
  Future<PickedFile?> choose() async =>
      PickedFile(name: name, read: () async => bytes);

  @override
  Future<String> store(Uint8List png) async {
    if (failures-- > 0) throw StateError("Nothing stores it");
    return address;
  }
}
