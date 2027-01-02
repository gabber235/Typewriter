import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The inspector on the definitions the engine and its extensions publish.
void main() {
  testWidgets("a field is named the way a person says it", (tester) async {
    await _inspect(tester, "Simple Message Action: keeper_thanks");

    for (final (said, written) in [
      ("When it is refused", "refused"),
      ("Then", "triggers"),
      ("Message", "message"),
    ]) {
      expect(find.text(said), findsWidgets);
      expect(find.text(written), findsNothing);
    }
  });

  testWidgets("an element reads from what comes in to what goes out", (
    tester,
  ) async {
    await _inspect(tester, "Simple Message Action: keeper_thanks");

    double top(String label) => tester.getTopLeft(find.text(label).first).dy;
    final steps = [
      for (final label in [
        "Inputs",
        "Runs",
        "Message",
        "Changes",
        "Then",
        "When it is refused",
        "Placement",
      ])
        top(label),
    ];
    expect(steps, [...steps]..sort());
  });

  testWidgets("a condition that still has to be written says so once, and is "
      "right as soon as it is", (tester) async {
    final panel = await _inspect(
      tester,
      "Simple Message Action: keeper_thanks",
      traits: [window(const Size(1400, 1800))],
    );
    const missing = "Fill this in before you publish.";

    await panel.eventually(() => expect(find.text("Runs"), findsOneWidget));
    await panel.tapOn(find.text("Always"));
    await panel.tapOn(find.text("Only when").last);
    await panel.eventually(() => expect(find.text(missing), findsOneWidget));

    await panel.field("Runs formula").type("true");
    await panel.press(LogicalKeyboardKey.tab);
    await panel.settle();
    expect(find.text(missing), findsNothing);
  });

  testWidgets("a value that holds one thing shows as that one thing", (
    tester,
  ) async {
    await _inspect(tester, "Variable: coins");

    expect(find.text("Default"), findsOneWidget);
    expect(find.text("Value"), findsNothing);
    expect(find.text("25"), findsOneWidget);
  });

  testWidgets("the header names what is selected and says where it lives", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Simple Message Action: keeper_thanks",
    );

    expect(panel.field("Name").value, "keeper_thanks");
    expect(
      panel.inspector.texts.join("\n"),
      stringContainsInOrder([
        "Simple message action in",
        "The keeper's request",
      ]),
    );
    expect(
      await panel.inspector.openMenu(),
      containsAll(["Open", "Duplicate", "Delete", "Move to", "Unlink"]),
    );
  });

  testWidgets("what a person reads stays in its place while the actions of "
      "another element are still asked for", (tester) async {
    const answer = Duration(milliseconds: 400);
    final panel = await _inspect(
      tester,
      "Simple Message Action: keeper_thanks",
      traits: [latency(answer)],
    );
    await panel.eventually(
      () => expect(panel.inspector.isEnabled("More actions"), isTrue),
    );
    final message = find.text("Message");

    panel.container.read(selectionProvider.notifier).selectAll([
      AuthoringResourceIdentifier.inScope(
        _scope,
        _named("Simple Message Action: ask_about_the_light"),
      ),
    ]);
    final places = <double>{};
    for (var waited = Duration.zero; waited < answer * 3;) {
      await tester.pump(ArrivalFilm.frame);
      waited += ArrivalFilm.frame;
      expect(find.textContaining("Loading"), findsNothing);
      if (panel.field("Name").value != "ask_about_the_light") continue;
      places.add(tester.getTopLeft(message.first).dy);
    }

    expect(places, hasLength(1), reason: "the fields jumped");
    expect(await panel.inspector.openMenu(), contains("Duplicate"));
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets("in a window $width wide the actions open beside the name", (
      tester,
    ) async {
      final panel = await _inspect(
        tester,
        "Simple Message Action: keeper_thanks",
        traits: [window(Size(width, 844))],
      );
      await panel.eventually(
        () => expect(panel.inspector.operations, contains("More actions")),
      );
      await panel.settle();

      final more = panel.inspector.operationPlaces.single;
      final pane = panel.inspector.rect;
      expect(
        pane.contains(more.topLeft) && pane.contains(more.bottomRight),
        isTrue,
      );
      expect(
        more.top,
        lessThan(tester.getRect(find.text("keeper_thanks").first).bottom),
      );
      expect(
        await panel.inspector.openMenu(),
        containsAll(["Open", "Duplicate", "Delete", "Move to"]),
      );
    });
  }

  for (final size in const [Size(390, 844), Size(800, 700)]) {
    testWidgets("in a window ${size.width.round()} wide the sheet is only "
        "there for something that is selected", (tester) async {
      final panel = await _inspect(
        tester,
        "Simple Message Action: keeper_thanks",
        traits: [window(size)],
      );
      await panel.settle();
      expect(panel.inspector.isOpen, isTrue);

      panel.container.read(selectionProvider.notifier).clear();
      await panel.settle();
      expect(panel.inspector.isOpen, isFalse, reason: "it stays open, empty");
    });

    testWidgets("a page opens without an empty sheet in a window "
        "${size.width.round()} wide", (tester) async {
      final panel = await _inspect(
        tester,
        "Simple Message Action: keeper_thanks",
        all: const [],
        traits: [window(size)],
        motion: true,
      );
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(ArrivalFilm.frame);
        expect(panel.inspector.isOpen, isFalse, reason: "in frame $frame");
      }
    });
  }

  testWidgets("a name that stands in the header leaves no empty part behind", (
    tester,
  ) async {
    final panel = await _inspect(tester, "Saved search: Harbour stories");

    expect(panel.field("Name").value, "Harbour stories");
    expect(find.text("Color"), findsWidgets);
    expect(find.text("Name"), findsNothing);
  });

  testWidgets("a new name in the header counts once typing ends", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Simple Message Action: keeper_thanks",
    );
    String? saved() => panel.container
        .read(realmEditingProvider(_scope))
        .document
        .catalog
        .appearanceOf(
          panel.container
              .read(realmEditingProvider(_scope))
              .document
              .resource(_named("Simple Message Action: keeper_thanks"))!,
        )
        .label;

    await panel.field("Name").type("keeper_grateful ");
    expect(saved(), "keeper_thanks");

    await panel.press(LogicalKeyboardKey.tab);
    expect(saved(), "keeper_grateful");
  });

  testWidgets("an element gives its name up like any other text", (
    tester,
  ) async {
    const named = "Simple Message Action: keeper_thanks";
    final panel = await _inspect(tester, named);

    await panel.field("Name").type("");
    await panel.press(LogicalKeyboardKey.tab);
    await panel.settle();

    expect(panel.field("Name").value, "");
    expect(
      panel.workingDocument.resource(_named(named))!.authoredField("name"),
      skir.DataValue.wrapStringValue(""),
    );
    expect(
      find.text("Give this entry a name to use it in formulas."),
      findsOne,
    );
  });

  testWidgets("a variable that loses its name is wrong at the title, which is "
      "marked and says so below it", (tester) async {
    final panel = await _inspect(tester, "Variable: coins");
    Well title() => tester.widget<Well>(
      find.descendant(of: find.byType(NameField), matching: find.byType(Well)),
    );
    Color? mark() => title().mark;
    expect(mark(), isNull);

    await panel.field("Name").type("");
    await panel.press(LogicalKeyboardKey.tab);
    await panel.settle();

    expect(mark(), isNotNull);
    expect(find.text("Must not be blank"), findsOne);
    expect(
      find.text("Give this entry a name to use it in formulas."),
      findsNothing,
    );
  });

  testWidgets(
    "a field is found by its name from anywhere on the page, also inside a folded part",
    (tester) async {
      final panel = await _inspect(tester, "Event: says_the_light_burns");
      await tester.tap(find.bySemanticsLabel("Collapse").first);
      await panel.settle();

      await panel.pressPrimary(LogicalKeyboardKey.keyF);
      await panel.eventually(
        () =>
            expect(find.text("Search a field or what is in it"), findsWidgets),
      );
      tester.testTextInput.enterText("triggers 1");
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);

      await panel.eventually(
        () => expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<PortableLocationTarget>()
              ?.location
              ?.path
              .diagnosticLabel,
          contains("triggers"),
        ),
      );
    },
  );

  testWidgets(
    "a folded link says where it leads and what makes it special, not "
    "what it fills in there",
    (tester) async {
      await _inspect(tester, "Random Gate: weather");

      expect(find.text("Calm sea"), findsWidgets);
      expect(find.text("weight 3"), findsOneWidget);
      expect(find.textContaining("Input value"), findsNothing);
    },
  );

  testWidgets("a folded part stays folded for the next of its kind", (
    tester,
  ) async {
    final panel = await _inspect(tester, "Event: says_the_light_burns");
    await tester.tap(find.bySemanticsLabel("Collapse").first);
    await panel.settle();
    await panel.eventually(
      () => expect(find.bySemanticsLabel("Collapse"), findsNothing),
    );

    panel.container.read(selectionProvider.notifier).selectAll([
      AuthoringResourceIdentifier.inScope(
        _scope,
        _named("Event: steps_ashore"),
      ),
    ]);
    await panel.settle();
    await panel.eventually(
      () => expect(panel.field("Name").value, "steps_ashore"),
    );
    expect(find.bySemanticsLabel("Collapse"), findsNothing);
    await tester.tap(find.bySemanticsLabel("Expand").first);
    await panel.eventually(
      () => expect(find.bySemanticsLabel("Collapse"), findsOneWidget),
    );
  });

  for (final place in ["Library", "Configurations", "Tags"]) {
    testWidgets("$place only holds things, so it opens no inspector", (
      tester,
    ) async {
      final panel = await _inspect(tester, "$place: $place");
      expect(panel.inspector.panes, isEmpty);
    });
  }

  testWidgets("a value that may be left out is switched on and off", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Drop Item Action: wreckage",
      adding: const [ExampleResource("Drop Item Action", "wreckage")],
    );
    expect(find.text("Y"), findsOneWidget, reason: "only its placement");
    expect(find.text("Use player location"), findsNothing);
    expect(find.textContaining("unavailable"), findsNothing);

    Finder switched() => find.descendant(
      of: find.byType(InspectorScaffold),
      matching: find.byType(Switch),
    );
    await panel.tapOn(switched().first);
    await panel.eventually(() => expect(find.text("Y"), findsNWidgets(2)));

    await panel.tapOn(switched().first);
    await panel.eventually(() => expect(find.text("Y"), findsOneWidget));
  });

  testWidgets("the numbers of a place stand side by side", (tester) async {
    await _inspect(
      tester,
      "Teleport Action: to_the_lamp",
      adding: const [
        ExampleResource(
          "Teleport Action",
          "to_the_lamp",
          fields: {
            "to": ExampleKind("Position", {
              "world": "minecraft:overworld",
              "x": 1.5,
              "y": 2.5,
              "z": 3.5,
            }),
          },
        ),
      ],
    );

    double top(String value) => tester.getCenter(find.text(value)).dy;
    expect(top("1.5"), top("2.5"));
    expect(top("2.5"), top("3.5"));
  });

  testWidgets("a book shows how it runs beside the other way, and goes back", (
    tester,
  ) async {
    const name = "Book: Toll gate";
    final panel = await _inspect(
      tester,
      name,
      traits: [window(const Size(1400, 1800))],
    );
    await panel.tapOn(find.text("Reuse"));
    skir.DataValue reuse() => panel.container
        .read(realmEditingProvider(_scope))
        .document
        .resource(_named(name))!
        .authoredField("reuse")!;

    const once =
        "This book runs on its own. Books that import it share the same entries.";
    expect(find.text("Runs once"), findsOneWidget);
    expect(find.text("Reusable"), findsOneWidget);
    expect(
      tester.getCenter(find.text("Runs once")).dx,
      lessThan(tester.getCenter(find.text("Reusable")).dx),
    );
    expect(find.text("Filled"), findsOneWidget);

    await panel.tapOn(find.text("Runs once"));
    await panel.eventually(() => expect(find.text(once), findsOneWidget));
    expect(find.text("Filled"), findsNothing);
    expect(reuse().enumCaseName, "Once");

    await panel.tapOn(find.text("Reusable"));
    await panel.eventually(() => expect(find.text("Filled"), findsOneWidget));
    expect(find.text(once), findsNothing);
  });

  testWidgets("a kind that is chosen again holds what it held, with its links, "
      "until the change is discarded", (tester) async {
    const name = "Book: Toll gate";
    final book = _named(name);
    final panel = await _inspect(
      tester,
      name,
      on: _showingSomething(book),
      traits: [window(const Size(1400, 1800))],
    );
    AuthoringDocument now() =>
        panel.container.read(realmEditingProvider(_scope)).document;
    Future<void> choose(String kind, String shows) async {
      await panel.tapOn(find.text(kind));
      await panel.eventually(() => expect(find.text(shows), findsOneWidget));
    }

    await panel.tapOn(find.text("Always"));
    await panel.tapOn(find.text("Never").last);
    await panel.tapOn(find.text("Reuse"));
    final before = now();
    expect(find.text("Discard"), findsOneWidget);
    expect(
      before
          .resource(book)!
          .authoredField("reuse")!
          .authoredField("shown")!
          .authoredItems,
      hasLength(1),
    );

    await choose("Runs once", "Discard");
    expect(now().resource(book)!.authoredField("reuse")!.enumCaseName, "Once");
    await choose("Reusable", "Filled");

    expect(now().resource(book), before.resource(book));
    expect(now().links, unorderedEquals(before.links));

    await panel.tapOn(find.text("Discard"));
    await panel.eventually(() => expect(find.text("Discard"), findsNothing));
    await choose("Runs once", "Discard");
    await choose("Reusable", "Filled");
    expect(find.text("Discard"), findsNothing);
  });

  testWidgets("a tag shows the books it brings in, and each can be left out "
      "there and used again", (tester) async {
    final panel = await _inspect(tester, "Book: Beyond the walls");
    List<String?> leftOut() => [
      for (final item
          in panel.world.requireRealm.document
              .resource(_named("Book: Beyond the walls"))!
              .authoredField("imports")!
              .authoredField("excludedBooks")!
              .authoredItems!)
        item.value.authoredLink?.target.resource.value,
    ];
    final market = _named("Book: Market days").value;
    final story = _named("Book: The drowned lighthouse").value;
    await panel.tapOn(find.text("Imports"));
    expect(find.text("Brings in 1"), findsOneWidget);

    await panel.tapOn(find.text("World"));
    await panel.tapOn(find.byTooltip("Leave out The drowned lighthouse"));
    await panel.eventually(() => expect(leftOut(), [market, story]));
    expect(find.text("Brings in nothing"), findsOneWidget);

    await panel.tapOn(find.byTooltip("Use Market days again"));
    await panel.eventually(() => expect(leftOut(), [story]));
    expect(find.text("Brings in 1"), findsOneWidget);
  });

  testWidgets("a book sets a value of its own over a shared one and lets it go "
      "again", (tester) async {
    final panel = await _inspect(tester, "Book: Beyond the walls");
    await panel.tapOn(find.text("Configuration"));
    await panel.eventually(
      () => expect(find.text("Harbour chat"), findsOneWidget),
    );

    await panel.tapOn(find.byTooltip("Set Prefix here"));
    final stop = find.byTooltip("Stop setting Prefix here");
    await panel.eventually(() => expect(stop, findsOneWidget));
    expect(find.text("Otherwise"), findsWidgets);

    await panel.tapOn(stop);
    await panel.eventually(() => expect(stop, findsNothing));
    expect(find.byTooltip("Set Prefix here"), findsOneWidget);
  });

  testWidgets("taking a configuration away says first what goes with it", (
    tester,
  ) async {
    final panel = await _inspect(tester, "Book: Market days");
    bool has(String name) => panel.container
        .read(realmEditingProvider(_scope))
        .document
        .entries
        .keys
        .any((it) => panel.workingDocument.nameOf(it) == name);
    await panel.tapOn(find.text("Configuration"));
    final remove = find.tooltip("Remove Priority here");
    await panel.eventually(() => expect(remove, findsOneWidget));
    expect(
      tester.getSemantics(remove).hint,
      contains("Nothing else uses Festival first, so it is deleted too."),
    );

    await tester.hold(remove, weight: HoldWeight.light);
    await panel.eventually(() => expect(remove, findsNothing));
    expect(has("Festival first"), isFalse);
    expect(has("Market voices"), isTrue);
    await panel.settle();
  });

  testWidgets("a configuration says what its scope is about", (tester) async {
    await _inspect(
      tester,
      ExampleRealm.named.firstWhere((it) => it.$1.endsWith("Harbour chat")).$1,
    );

    expect(find.text("Where it counts"), findsOneWidget);
  });

  testWidgets("a chosen kind is never cut short with large text", (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _inspect(
      tester,
      "Give Item Action: give_oil",
      adding: const [
        ExampleResource(
          "Give Item Action",
          "give_oil",
          fields: {
            "item": ExampleKind("Minecraft item", {
              "type": "minecraft:potion",
              "amount": 1,
              "components": ExampleKind("On top of its type", {
                "overrides": <Object?>[],
                "removed": <Object?>[],
              }),
            }),
          },
        ),
      ],
      traits: [window(const Size(960, 1100))],
    );

    await tester.ensureVisible(find.text("On top of its type"));
    await tester.pump();
    final label = tester.renderObject<RenderParagraph>(
      find
          .descendant(
            of: find.byType(ChoiceControl<int>),
            matching: find.text("On top of its type").hitTestable(),
          )
          .first,
    );
    expect(label.didExceedMaxLines, isFalse);
    expect(
      label.size.width,
      greaterThanOrEqualTo(label.getMinIntrinsicWidth(0)),
    );
    expect(label.maxLines, isNull);
  });

  testWidgets("a kind that is clicked stays under the pointer while what is "
      "below it goes", (tester) async {
    final panel = await _inspect(
      tester,
      "Book: Toll gate",
      traits: [window(const Size(1400, 420))],
      motion: true,
    );
    await panel.tapOn(find.text("Reuse"));
    final once = find.text("Runs once");
    final scroll = find
        .ancestor(of: once, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    position.jumpTo(
      min(
        position.maxScrollExtent,
        tester.getCenter(once).dy - tester.getRect(scroll).top - 60,
      ),
    );
    await panel.settle();
    expect(position.pixels, greaterThan(40));
    final at = tester.getCenter(once);
    expect(tester.getRect(scroll).contains(at), isTrue);

    await tester.tapAt(at);
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 25));
      expect(tester.getCenter(once).dy, moreOrLessEquals(at.dy, epsilon: 0.5));
    }
    await panel.settle();
    expect(find.text("Filled"), findsNothing);

    position.jumpTo(0);
    await panel.settle();
    expect(find.text("Filled"), findsNothing);
  });

  testWidgets("a kind without fields is found in a long choice and chosen", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Give Item Action: give_oil",
      adding: const [
        ExampleResource(
          "Give Item Action",
          "give_oil",
          fields: {
            "item": ExampleKind("Minecraft item", {
              "type": "minecraft:potion",
              "amount": 1,
              "components": ExampleKind("On top of its type", {
                "overrides": [
                  ExampleKind("Repair cost", {"levels": 3}),
                ],
                "removed": <Object?>[],
              }),
            }),
          },
        ),
      ],
    );
    Finder kind(String name) => find.widgetWithText(Dropdown<int>, name);
    final chosen = kind("Repair cost");
    if (chosen.evaluate().isEmpty) {
      final row = find.textContaining("Repair cost").first;
      await tester.ensureVisible(row);
      await panel.tapOn(row);
      await panel.eventually(() => expect(chosen, findsOneWidget));
    }

    await tester.ensureVisible(chosen);
    await panel.tapOn(chosen);
    final choices = OpenChoicesDriver(tester);
    await choices.search("never takes damage");
    expect(choices.choice("Unbreakable"), findsOneWidget);
    expect(choices.choice("Repair cost"), findsNothing);
    await panel.press(LogicalKeyboardKey.enter);

    await panel.eventually(() => expect(kind("Unbreakable"), findsOneWidget));
    expect(find.text("The item never takes damage."), findsOneWidget);
    expect(find.text("Levels"), findsNothing);
  });

  testWidgets("the parts of an item say what they are and hold", (
    tester,
  ) async {
    await _inspect(
      tester,
      "Give Item Action: give_oil",
      adding: const [
        ExampleResource(
          "Give Item Action",
          "give_oil",
          fields: {
            "item": ExampleKind("Minecraft item", {
              "type": "minecraft:potion",
              "amount": 3,
              "components": ExampleKind("On top of its type", {
                "overrides": [
                  ExampleKind("Custom name", {"text": "<gold>Lantern oil"}),
                  ExampleKind("Dyed color", {"color": 0xffd9822b}),
                  ExampleKind("Unbreakable"),
                ],
                "removed": <Object?>[],
              }),
            }),
          },
        ),
      ],
    );

    for (final (kind, inside) in [
      ("Custom name", "Lantern oil"),
      ("Dyed color", "#D9822B"),
    ]) {
      expect(
        tester.getCenter(find.text(kind)).dx,
        lessThan(tester.getCenter(find.text(inside)).dx),
      );
    }
    expect(find.text("Unbreakable"), findsOneWidget);
    expect(find.text("On top of its type"), findsOneWidget);
  });

  testWidgets("what the Realm leaves out of a value shows as its default", (
    tester,
  ) async {
    const oil = ExampleResource(
      "Give Item Action",
      "give_oil",
      fields: {
        "item": ExampleKind("Minecraft item", {"type": "minecraft:potion"}),
      },
    );
    final edit = AuthoringEdit.fromDocument(exampleRealmWith([oil]));
    final at = authoredFieldLocation(oil.id, ["item", "value"]);
    final whole = edit.resource(oil.id)!.authoredField("item")!;
    final item = whole.authoredField("value")!;
    edit.set(
      at,
      item.withAuthoredPayload(
        skir.DataValue.createRecord(
          fields: [
            skir.FieldValue(name: "type", value: item.authoredField("type")!),
          ],
        ),
      ),
    );
    final panel = await _inspect(
      tester,
      "Give Item Action: give_oil",
      on: edit.toDocument(),
    );

    expect(find.textContaining("unavailable"), findsNothing);
    expect(panel.field("Amount").value, "1");
    expect(find.text("Components"), findsOneWidget);

    await panel.field("Amount").type("5");
    await panel.press(LogicalKeyboardKey.tab);
    expect(panel.field("Amount").value, "5");
  });

  testWidgets("every published value shows its fields", (tester) async {
    final content = ExampleRealm.values;
    final published = [
      for (final it in content.named)
        if (it.$1.startsWith("Definition: ")) it,
    ];
    expect(published.length, greaterThan(500));
    final values = Cases.now.of(published, short: 40);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(content: content.document),
    ]);
    final workspace = await panel.openEditing();
    final open = ValueNotifier(values.first.$2);
    addTearDown(open.dispose);
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: open,
            builder: (context, resource, _) => AuthoredResourceInspection(
              key: ValueKey(resource),
              resource: resource,
              workspace: workspace,
              commands: panel.world.requireRealm.commands,
            ),
          ),
        ),
      ),
    );

    final faults = <String, List<String>>{};
    for (final (index, (name, resource)) in values.indexed) {
      // Closed inspectors are only collected while real time passes. Without it
      // they add up to several gigabytes.
      if (index % 40 == 0) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
      }
      open.value = resource;
      await tester.pump(const Duration(milliseconds: 60));
      final shown = {
        for (final it
            in find
                .descendant(
                  of: find.byKey(ValueKey(resource)),
                  matching: find.byType(RichText),
                )
                .evaluate())
          (it.widget as RichText).text.toPlainText(),
      };
      final wrong = [
        if (shown.isEmpty) "Nothing is shown",
        for (final text in shown)
          if (_fault.hasMatch(text)) text,
        if (tester.takeException() case final error?)
          "$error".split("\n").first,
      ];
      for (final fault in wrong) {
        faults.putIfAbsent(fault, () => []).add(name);
      }
    }
    await panel.settle();
    expect(faults, isEmpty);
  });

  testWidgets("the shipped search and picker layouts draw in the real panel", (
    tester,
  ) async {
    final document = ExampleRealm.document;
    final issues = ResourceIssues.evaluate(document: document);
    final pairs = <(skir.PresentationRole, skir.ResourceId, String)>[];
    for (final role in const [
      skir.PresentationRole.resourceSearchResult,
      skir.PresentationRole.referencePickerResult,
    ]) {
      final seen = <skir.TypeDefinitionId>{};
      for (final (name, id) in ExampleRealm.named) {
        final record = document.resource(id);
        if (record == null) continue;
        final type = record.configuration;
        if (!seen.add(type.definition)) continue;
        if (document.catalog.selectPresentation(type, role)
            is SelectedEditorPresentation) {
          pairs.add((role, id, name));
        }
      }
    }
    expect(
      pairs.where((it) => it.$1 == skir.PresentationRole.resourceSearchResult),
      isNotEmpty,
    );
    expect(
      pairs.where((it) => it.$1 == skir.PresentationRole.referencePickerResult),
      isNotEmpty,
    );

    final shown = ValueNotifier(pairs.first);
    addTearDown(shown.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 600,
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, current, _) => AuthoredResourceSearchResult(
              key: ValueKey((current.$1, current.$2)),
              document: document,
              issues: issues,
              resource: current.$2,
              row: SearchResultRowContext(
                result: SearchResult(
                  id: current.$2.value,
                  type: authoringResourceSearchResultType,
                  payload: current.$2,
                ),
                selected: false,
                focused: false,
                loading: false,
                onTap: () {},
              ),
              role: current.$1,
              density: SearchResultDensity.row,
              fallbackLabel: current.$3,
            ),
          ),
        ),
      ),
    );

    final faults = <String, List<String>>{};
    for (final pair in pairs) {
      shown.value = pair;
      await tester.pump();
      final texts = {
        for (final it
            in find
                .descendant(
                  of: find.byType(AuthoredResourceSearchResult),
                  matching: find.byType(RichText),
                )
                .evaluate())
          (it.widget as RichText).text.toPlainText(),
      };
      final wrong = [
        if (texts.isEmpty) "Nothing is shown",
        for (final text in texts)
          if (_fault.hasMatch(text)) text,
        if (tester.takeException() case final error?)
          "$error".split("\n").first,
      ];
      for (final fault in wrong) {
        faults.putIfAbsent(fault, () => []).add("${pair.$1}: ${pair.$3}");
      }
    }
    await panel.settle();
    expect(faults, isEmpty);
  });

  testWidgets("the header counts the problems and goes to one", (tester) async {
    final panel = await _inspect(
      tester,
      "Drop Item Action: wreckage",
      adding: const [ExampleResource("Drop Item Action", "wreckage")],
    );
    await panel.eventually(
      () => expect(find.byTooltip("1 problem. Go to it"), findsOneWidget),
    );

    await panel.tapOn(find.byTooltip("1 problem. Go to it"));
    await panel.eventually(
      () => expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PortableLocationTarget>()
            ?.location
            ?.path
            .diagnosticLabel,
        contains("item"),
      ),
    );
  });

  testWidgets("a value someone else saved first asks which one stays", (
    tester,
  ) async {
    const name = "Simple Message Action: ask_about_the_light";
    final message = authoredFieldLocation(_named(name), ["message", "value"]);
    final panel = await _inspect(
      tester,
      name,
      traits: [
        someoneElseSavesFirst(
          (edit) => edit.set(message, skir.DataValue.wrapStringValue("Theirs")),
        ),
      ],
    );

    await panel.field("Message").type("Mine");
    await panel.press(LogicalKeyboardKey.tab);
    await panel.eventually(
      () => expect(find.text("Review changes"), findsOneWidget),
    );
    expect(panel.field("Message").value, "Mine");
    expect(find.text("Apply"), findsNothing);

    await tester.ensureVisible(find.text("Discard"));
    await panel.tapOn(find.text("Discard"));
    await panel.eventually(
      () => expect(panel.field("Message").value, "Theirs"),
    );
    expect(find.text("Review changes"), findsNothing);
  });

  testWidgets("a conflict on the open page is asked about once", (
    tester,
  ) async {
    const page = "Sequence: The keeper's request";
    final resource = _named(page);
    final panel = await _inspect(
      tester,
      page,
      traits: [
        bothChange(
          resource,
          mine: (edit) => edit.set(
            authoredFieldLocation(resource, ["name"]),
            skir.DataValue.wrapStringValue("Mine"),
          ),
          theirs: (edit) => edit.set(
            authoredFieldLocation(resource, ["name"]),
            skir.DataValue.wrapStringValue("Theirs"),
          ),
        ),
      ],
    );

    await panel.eventually(
      () => expect(find.text("Review changes"), findsWidgets),
    );
    await panel.settle();
    expect(find.text("Review changes"), findsOneWidget);
  });

  testWidgets("a lowered sheet on a phone shows its actions whole", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Simple Message Action: keeper_thanks",
      traits: [window(const Size(390, 844))],
    );

    await panel.eventually(() => expect(panel.inspector.isOpen, isTrue));
    await panel.eventually(
      () => expect(find.byType(InspectorOperations), findsOneWidget),
    );
    await panel.settle();
    final actions = tester.getRect(find.byType(InspectorOperations));
    expect(actions.height, greaterThan(0));
    // The card cuts off what does not fit, and is smaller than the sheet.
    final card = tester.getRect(
      find
          .ancestor(
            of: find.byType(InspectorOperations),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    expect(actions.bottom, lessThanOrEqualTo(card.bottom));
  });

  test("a field with its default can be looked for", () {
    final tag = _named("Tag: Harbour");
    List<skir.ValuePath> places(AuthoringDocument document) => [
      for (final place in findableFields(document, tag)) place.path,
    ];

    expect(places(ExampleRealm.document), contains(_color(tag).path));
    expect(places(_defaultColorOf([tag])), places(ExampleRealm.document));
  });

  group("several at once", () {
    final tags = [
      for (final (name, resource) in ExampleRealm.named)
        if (name.startsWith("Tag: ")) resource,
    ];

    AuthoringDocument document(PanelDriver panel) =>
        panel.container.read(realmEditingProvider(_scope)).document;

    Set<String> colors(PanelDriver panel) => {
      for (final tag in tags)
        document(panel)
            .valueAt(_color(tag))!
            .colorOf(document(panel).typeAt(_color(tag)))!
            .formatHex(includeAlpha: false),
    };

    testWidgets("a color that differs is made the same in one step", (
      tester,
    ) async {
      final panel = await _inspect(tester, "Tag: Harbour", all: tags);
      final before = colors(panel);
      expect(before, hasLength(tags.length));

      await tester.tap(find.text("${tags.length} different values"));
      await panel.eventually(
        () => expect(find.text(before.first), findsOneWidget),
      );
      await tester.tap(find.text(before.first));
      await panel.eventually(() => expect(colors(panel), {before.first}));

      await panel.eventually(
        () => expect(find.textContaining("different values"), findsNothing),
      );

      await panel.pressPrimary(LogicalKeyboardKey.keyZ);
      await panel.eventually(() => expect(colors(panel), before));
    });

    for (final (which, omitting) in [
      ("the first", tags.first),
      ("another", tags.last),
    ]) {
      testWidgets("a color that $which leaves at its default differs from the "
          "others", (tester) async {
        final panel = await _inspect(
          tester,
          ExampleRealm.content.named.firstWhere((it) => it.$2 == tags.first).$1,
          all: tags,
          on: _defaultColorOf([omitting]),
        );
        expect(find.text("Color"), findsOneWidget);
        final other = tags.firstWhere((tag) => tag != omitting);
        final kept = document(panel).valueAt(_color(other))!;

        await tester.tap(find.textContaining("different values"));
        final wanted = kept
            .colorOf(document(panel).typeAt(_color(other)))!
            .formatHex(includeAlpha: false);
        await panel.eventually(() => expect(find.text(wanted), findsOneWidget));
        await tester.tap(find.text(wanted));

        await panel.eventually(() => expect(colors(panel), {wanted}));
      });
    }

    testWidgets("a change reaches the others that had the default", (
      tester,
    ) async {
      final panel = await _inspect(
        tester,
        "Tag: Harbour",
        all: tags,
        on: _defaultColorOf(tags),
      );
      expect(find.text("Color"), findsOneWidget);
      expect(find.textContaining("different values"), findsNothing);
      final color = ExampleRealm.document.valueAt(_color(tags.first))!;

      final together = panel.container
          .read(realmEditingProvider(_scope))
          .attachTogether(tags);
      addTearDown(together.detach);
      together
          .edit(
            label: "Change color",
            apply: (edit) => edit.set(_color(tags.first), color),
          )
          .requireAccepted();
      await panel.settle();

      expect(colors(panel), hasLength(1));
      for (final tag in tags) {
        expect(document(panel).valueAt(_color(tag)), color);
      }
    });

    testWidgets("somebody else may delete one of them", (tester) async {
      final notes = [
        for (final (name, resource) in ExampleRealm.named)
          if (name.startsWith("Simple Message Action: ")) resource,
      ].take(2).toList();
      final panel = await _inspect(
        tester,
        ExampleRealm.named.firstWhere((it) => it.$2 == notes.first).$1,
        all: notes,
      );

      panel.world.requireRealm.remoteChange((edit) => edit.delete(notes.last));

      await panel.eventually(
        () => expect(document(panel).resource(notes.last), isNull),
      );
      await panel.settle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ResourceInspectionHeader), findsOneWidget);
    });

    testWidgets("a message that differs is offered by what it says", (
      tester,
    ) async {
      const messages = [
        "Simple Message Action: calm_sea",
        "Simple Message Action: storm_warning",
        "Simple Message Action: welcome",
      ];
      final panel = await _inspect(
        tester,
        messages.first,
        all: [for (final message in messages) _named(message)],
      );

      await tester.tap(find.text("3 different values"));
      final counts = find.text("In 1 of 3");
      await panel.eventually(() => expect(counts, findsNWidgets(3)));

      final offered = [
        for (final count in counts.evaluate())
          tester
              .widget<Text>(
                find
                    .descendant(
                      of: find
                          .ancestor(
                            of: find.byElementPredicate((it) => it == count),
                            matching: find.byType(Column),
                          )
                          .first,
                      matching: find.byType(Text),
                    )
                    .first,
              )
              .data,
      ];
      expect(offered, [
        startsWith("The sea is calm"),
        startsWith("Black clouds"),
        startsWith('"Welcome ashore'),
      ]);
    });

    testWidgets("what belongs to one of them is left out", (tester) async {
      await _inspect(tester, "Tag: Harbour", all: tags);

      expect(find.text("Color"), findsOneWidget);
      expect(find.text("Name"), findsNothing);
      expect(find.text("Parents"), findsNothing);
    });
  });
}

/// The example realm in which the color of a tag has a default, which
/// [following] follow because they store none.
AuthoringDocument _defaultColorOf(Iterable<skir.ResourceId> following) {
  final document = ExampleRealm.document;
  final tag = document.resource(following.first)!.configuration.definition;
  final color = document
      .resource(following.first)!
      .authoredField("color")!
      .withAuthoredPayload(skir.DataValue.wrapInteger("4279383126"));
  final snapshot = document.catalog.snapshot;
  return document.copyWith(
    catalog: CheckedEditorCatalog(
      (snapshot.toMutable()
            ..types = [
              for (final type in snapshot.types)
                if (type.definition.id == tag)
                  _withDefaultColor(type, color)
                else
                  type,
            ])
          .toFrozen(),
    ),
    entries: {
      ...document.entries,
      for (final id in following)
        id: skir.AuthoringResource(
          id: id,
          content:
              (document.resource(id)!.toMutable()
                    ..fields = document
                        .resource(id)!
                        .fields
                        .where((it) => it.name != "color"))
                  .toFrozen(),
        ),
    },
  );
}

skir.PublishedType _withDefaultColor(
  skir.PublishedType tag,
  skir.DataValue color,
) {
  final record =
      (tag.definition.representation
              as skir.RepresentationTemplate_recordWrapper)
          .value;
  return (tag.toMutable()
        ..definition =
            (tag.definition.toMutable()
                  ..representation = skir.RepresentationTemplate.createRecord(
                    form: record.form,
                    fields: [
                      for (final field in record.fields)
                        if (field.owner.name == "color")
                          (field.toMutable()
                                ..fallback = skir.FieldDefault(
                                  owner: field.owner,
                                  value: color,
                                ))
                              .toFrozen()
                        else
                          field,
                    ],
                  ))
                .toFrozen())
      .toFrozen();
}

/// What the renderer says when a definition leaves it no way to draw a part.
/// Only a developer can do something about it, so a creator may never read it.
final _fault = RegExp(
  "unavailable|cannot be shown|not implemented|recursive|conflicting|"
  "No default presentation|must be",
);

skir.ValueLocation _color(skir.ResourceId tag) =>
    skir.ValueLocation(resource: tag, path: editorRootPath.field("color"));

/// The example realm in which [book] shows one thing to the books that use it.
AuthoringDocument _showingSomething(skir.ResourceId book) {
  final document = ExampleRealm.document;
  final shown = authoredFieldLocation(book, ["reuse", "shown"]);
  final edit = AuthoringEdit.fromDocument(document)
    ..linkDropped(shown, [
      document.resources.keys.firstWhere(
        (it) =>
            document.bookOf(it, ExampleRealm.catalog) == book &&
            document.canLinkAll(shown, [it]),
      ),
    ]);
  return edit.toDocument();
}

skir.ResourceId _named(String named, [AuthoringDocument? document]) =>
    ExampleContent.namesIn(document ?? ExampleRealm.document)
        .firstWhere((it) => it.$1 == named)
        .$2;

/// Opens the example realm, with what it is [adding] or as it is [on], at the
/// resource [named] so, with it or [all] of these selected.
Future<PanelDriver> _inspect(
  WidgetTester tester,
  String named, {
  List<skir.ResourceId>? all,
  List<ExampleResource> adding = const [],
  AuthoringDocument? on,
  List<Trait> traits = const [],
  bool motion = false,
}) {
  final document = on ?? exampleRealmWith(adding);
  final resource = _named(named, document);
  return tester.pumpPanel(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document),
      selected([
        for (final it in all ?? [resource])
          AuthoringResourceIdentifier.inScope(_scope, it),
      ]),
      ...traits,
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(_scope, document.open(resource)),
    ),
    motion: motion,
  );
}

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);
