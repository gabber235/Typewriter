import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The inspector on the definitions the engine and its extensions publish.
void main() {
  testWidgets("a field is named the way a person says it", (tester) async {
    await _inspect(tester, "Simple Message Action Entry: keeper_thanks");

    for (final (said, written) in [
      ("Refused", "refused"),
      ("Triggers", "triggers"),
      ("Message", "message"),
    ]) {
      expect(find.text(said), findsWidgets);
      expect(find.text(written), findsNothing);
    }
  });

  testWidgets("what makes an element what it is comes before where it sits", (
    tester,
  ) async {
    await _inspect(tester, "Simple Message Action Entry: keeper_thanks");

    double top(String label) => tester.getTopLeft(find.text(label).first).dy;
    expect(top("Message"), lessThan(top("Triggers")));
    expect(top("Triggers"), lessThan(top("Placement")));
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
      "Simple Message Action Entry: keeper_thanks",
    );

    expect(panel.field("Name").value, "keeper_thanks");
    expect(
      panel.inspector.texts.join("\n"),
      stringContainsInOrder([
        "Simple message action entry in",
        "The keeper's request",
      ]),
    );
    expect(panel.inspector.operations, ["Open", "Delete"]);
  });

  testWidgets("a new name in the header counts once typing ends", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Simple Message Action Entry: keeper_thanks",
    );
    String? saved() => panel.container
        .read(realmEditingProvider(_scope))
        .document
        .catalog
        .appearanceOf(
          panel.container
              .read(realmEditingProvider(_scope))
              .document
              .resource(_named("Simple Message Action Entry: keeper_thanks"))!,
        )
        .label;

    await panel.field("Name").type("keeper_grateful ");
    expect(saved(), "keeper_thanks");

    await panel.press(LogicalKeyboardKey.tab);
    expect(saved(), "keeper_grateful");
  });

  testWidgets("a field is found by its name, also inside a folded part", (
    tester,
  ) async {
    final panel = await _inspect(tester, "Event: says_the_light_burns");
    await tester.tap(find.bySemanticsLabel("Collapse").first);
    await panel.settle();

    await tester.tap(find.bySemanticsLabel("Find a field"));
    await panel.eventually(
      () => expect(find.text("Search a field or what is in it"), findsWidgets),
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
  });

  testWidgets("a folded part stays folded for the next of its kind", (
    tester,
  ) async {
    final panel = await _inspect(tester, "Event: says_the_light_burns");
    final folds = find.bySemanticsLabel("Expand").evaluate().length;
    await tester.tap(find.bySemanticsLabel("Collapse").first);
    await panel.settle();
    await panel.eventually(
      () => expect(find.bySemanticsLabel("Expand"), findsNWidgets(folds + 1)),
    );

    panel.container.read(selectionProvider.notifier).selectAll([
      AuthoringResourceIdentifier.inScope(
        _scope,
        _named("Event: steps_ashore"),
      ),
    ]);
    await panel.settle();
    await panel.eventually(
      () => expect(find.bySemanticsLabel("Expand"), findsNWidgets(folds + 1)),
    );
  });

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

  testWidgets("the parts of an item say what they are", (tester) async {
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
              "components": ExampleKind("Inherited", {
                "overrides": [
                  ExampleKind("Custom name", {"text": "<gold>Lantern oil"}),
                  ExampleKind("Dyed color", {"color": 0xffd9822b}),
                ],
                "removed": <Object?>[],
              }),
            }),
          },
        ),
      ],
    );

    expect(find.text("Custom name"), findsOneWidget);
    expect(find.text("Dyed color"), findsOneWidget);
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

  testWidgets("the header counts the problems and goes to the first", (
    tester,
  ) async {
    final panel = await _inspect(
      tester,
      "Drop Item Action: wreckage",
      adding: const [ExampleResource("Drop Item Action", "wreckage")],
    );
    await panel.eventually(
      () => expect(
        find.byTooltip("1 problem. Go to the first one"),
        findsOneWidget,
      ),
    );

    await panel.tapOn(find.byTooltip("1 problem. Go to the first one"));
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
    const name = "Simple Message Action Entry: ask_about_the_light";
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

    await panel.tapOn(find.text("Discard"));
    await panel.eventually(
      () => expect(panel.field("Message").value, "Theirs"),
    );
    expect(find.text("Review changes"), findsNothing);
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
            .resource(tag)!
            .authoredField("color")!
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

    testWidgets("what belongs to one of them is left out", (tester) async {
      await _inspect(tester, "Tag: Harbour", all: tags);

      expect(find.text("Color"), findsOneWidget);
      expect(find.text("Name"), findsNothing);
      expect(find.text("Parents"), findsNothing);
    });
  });
}

skir.ValueLocation _color(skir.ResourceId tag) =>
    skir.ValueLocation(resource: tag, path: editorRootPath.field("color"));

skir.ResourceId _named(String named, [AuthoringDocument? document]) =>
    ExampleRealm.namesIn(document ?? ExampleRealm.document)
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
  );
}

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);
