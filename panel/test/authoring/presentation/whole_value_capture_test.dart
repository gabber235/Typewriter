import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _spot = skir.TypeUse.wrapNamed(typeUse("Spot"));
final _plain = skir.TypeUse.wrapNamed(typeUse("Plain"));
final _number = skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour);

/// A gift with a place and an item, each below a Var and each presented by its
/// own type, as Basic does for positions and items: buttons that fill the
/// whole value above what edits it. An item is one of [kinds], of which Ticket
/// has a presentation of its own and Box holds another item. The held item is
/// always a Plain one. The gift takes items of the type [takes]. While
/// [sealed], Item lists its kinds and nobody can add one.
AuthoringDocument _gift({
  required List<String> kinds,
  required skir.DataValue item,
  String takes = "Item",
  bool sealed = false,
}) {
  final taken = skir.TypeUse.wrapNamed(typeUse(takes));
  final whole = skir.BindingRef(
    bindingId: configuredValueBindingId,
    path: editorRootPath,
  );
  skir.EditorAction ask(String event, skir.TypeUse type) =>
      skir.EditorAction.createEmit(
        event: typeUse(event).definition,
        fields: [
          skir.EmitFieldValue(
            name: "into",
            value: skir.ExpressionNode.createBoundPath(
              input: skir.ExpressionInput(
                binding: whole.bindingId,
                path: whole.path,
              ),
              type: type.portableTemplate,
            ),
          ),
        ],
      );
  final remaining = presentationNode(
    "remaining",
    skir.PresentationElement.wrapRemainingFields(
      skir.RemainingFieldsElement.defaultInstance,
    ),
  );
  skir.PresentationNode button(
    String label,
    skir.EditorAction action, [
    List<skir.SecondaryAction> secondary = const [],
  ]) => presentationNode(
    "fill",
    skir.PresentationElement.createButton(
      label: textLiteral(label),
      icon: null,
      appearance: null,
      action: action,
      secondary: secondary,
      consequence: null,
    ),
  );
  final layouts = {
    "Gift": [remaining],
    "Spot": [
      button("Use position", ask("UseSpot", _spot), [
        skir.SecondaryAction(
          actionId: "targeted",
          icon: textLiteral("mdi:crosshairs-gps"),
          label: textLiteral("Use targeted block"),
          action: ask("UseTargetedSpot", _spot),
          consequence: null,
        ),
      ]),
      remaining,
    ],
    "Item": [
      button("Use held item", ask("UseHeld", _plain)),
      presentationNode(
        "kind",
        skir.PresentationElement.wrapPolymorphicInput(
          (skir.PolymorphicControl.mutable()
                ..control =
                    (skir.BoundControl.defaultInstance.toMutable()
                          ..binding = whole)
                        .toFrozen())
              .toFrozen(),
        ),
      ),
    ],
    if (kinds.contains("Ticket"))
      "Ticket": [
        presentationNode("ticket", textElement(textLiteral("Admits one"))),
        remaining,
      ],
  };
  final descriptors = {
    for (final name in layouts.keys)
      name: inspectorDescriptor(name, typeUse(name).definition),
  };
  final types = [
    ...formulaTypes,
    declaredRecord("Spot", fields: {"x": _number}),
    declaredRecord("Item", open: !sealed, cases: sealed ? kinds : null),
    for (final kind in kinds)
      declaredRecord(
        kind,
        fields: {
          if (kind == "Box")
            "content": typeUse("Item").definition
          else
            "title": skir.ScalarKind.text,
        },
        parents: ["Item"],
      ),
    declaredRecord(
      "Gift",
      fields: {
        "spot": skir.TypeUse.wrapNamed(chainVar(_spot)).portableTemplate,
        "item": skir.TypeUse.wrapNamed(chainVar(taken)).portableTemplate,
      },
    ),
  ];
  final catalog = CheckedEditorCatalog(
    (authoredCatalog(types).snapshot.toMutable()
          ..presentations = [...descriptors.values]
          ..presentationMaterials = [
            for (final MapEntry(:key, :value) in layouts.entries)
              inspectorMaterial(descriptors[key]!, value),
          ])
        .toFrozen(),
  );
  return authoredDoc([
    authoredRecord("gift", {
      "spot": plainChainVar(_spot, _at(1)),
      "item": plainChainVar(taken, item),
    }, type: typeUse("Gift")),
  ], catalog: catalog).document;
}

skir.DataValue _at(double x) =>
    namedRecordOf(typeUse("Spot"), {"x": skir.DataValue.wrapFloat(x)});

skir.DataValue _itemOf(String kind, String title) =>
    namedRecordOf(typeUse(kind), {"title": textValue(title)});

final _spotPlace = valueAt("gift", ["spot", "value"]);
final _itemPlace = valueAt("gift", ["item", "value"]);

void main() {
  late PanelDriver panel;
  late RealmEditing workspace;

  /// Opens [document] for an author who chose Steve. Its gift configures the
  /// field [configures] too, in an override saved in the gift itself, or in
  /// none while it is not [overridden].
  Future<void> open(
    WidgetTester tester,
    AuthoringDocument document, {
    String? configures,
    bool overridden = true,
  }) async {
    panel = await tester.pumpPanel([
      ...adaServing(document),
      playersOnline(const ["Steve"]),
    ]);
    final scope = panel.world.requireRealm.scope;
    final players = await panel.loaded(onlinePlayersProvider(scope));
    panel.container
        .read(chosenPlayerProvider(scope).notifier)
        .choose(players.requireValue.single);
    workspace = await panel.openEditing();
    // The servers here can fill a field. Each test says with what.
    panel.world.requireEngines.answerEdit = (edit) =>
        throw StateError("Nobody said what fills ${edit.ask.event}");
    if (configures != null) {
      final at = valueAt("gift", [configures]);
      final gift = typeUse("Gift");
      panel.world.requireRealm.answerInspection = (request) async {
        final value = workspace.document
            .resource(at.resource)!
            .authoredField(configures)!;
        return skir.InspectResourceResult.createResolved(
          revision: request.revision,
          sections: [
            skir.InspectorSection(
              id: skir.InspectorSectionId(
                part_: skir.PresentationPartId(
                  owner: testTypeId("Configurations"),
                  name: "styles",
                ),
                subjectType: gift,
              ),
              writer: skir.InspectorWriter.configuration,
              sources: [at.resource],
              local: overridden ? at.resource : null,
              fields: [
                skir.InspectorField(
                  path: at.path,
                  type: workspace.document.catalog
                      .fields(selectionOfUse(gift))
                      .firstWhere((field) => field.template.key == configures)
                      .type!,
                  expandable: false,
                  canPin: !overridden,
                  layers: [
                    skir.InspectorLayer(
                      at: overridden ? at : null,
                      value: value,
                      during: null,
                      book: null,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      };
    }
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: _spotPlace.resource,
            workspace: workspace,
            commands: panel.world.requireRealm.commands,
            commitPolicy: EditorCommitPolicy.applyResource,
          ),
        ),
      ),
    );
    await panel.settle();
  }

  /// The server answers each ask with what [values] holds for its event, once
  /// [after] is done.
  List<skir.ValueLocation> answer(
    Map<String, skir.DataValue> values, {
    Future<void>? after,
  }) {
    final asked = <skir.ValueLocation>[];
    final realm = panel.world.requireRealm;
    panel.world.requireEngines.answerEdit = (edit) async {
      final into = edit.ask.event.destination!;
      asked.add(into);
      await after;
      final event = edit.ask.event.authoredActualType!;
      final value = values.entries
          .singleWhere((entry) => typeUse(entry.key) == event)
          .value;
      return skir.FieldEditOutcome.createCommitted(
        commit: realm.fill(into, value),
        at: into,
      );
    };
    return asked;
  }

  skir.DataValue? read(skir.ValueLocation at) =>
      switch (workspace.document.read(at)) {
        PortablePathValue(:final value) => value,
        _ => null,
      };

  /// Whether [button] itself reads that it waits, beside its name.
  bool waits(Finder button) =>
      panel.tester.getSemantics(button).label.contains("in progress");

  testWidgets("a place below a Var is filled whole by either action, which "
      "keeps the focus, and is taken back", (tester) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
    );
    final asked = answer({"UseSpot": _at(8), "UseTargetedSpot": _at(9)});

    await panel.activateWithKeyboard(find.text("Use position"));
    await panel.settle();
    expect(read(_spotPlace), _at(8));
    expect(panel.holdsFocus(find.text("Use position")), isTrue);

    await panel.activateWithKeyboard(find.tooltip("Use targeted block"));
    await panel.settle();
    expect(read(_spotPlace), _at(9));
    expect(panel.holdsFocus(find.tooltip("Use targeted block")), isTrue);
    expect(asked, [_spotPlace, _spotPlace]);

    // Only the newest fill can be taken back here, not the one before it.
    await panel.undoLastFill();
    expect(read(_spotPlace), _at(8));
    expect(read(_itemPlace), _itemOf("Plain", "Bread"));
  });

  for (final sealed in [false, true]) {
    testWidgets("a kind with its own presentation keeps the buttons and the "
        "choice of its ${sealed ? "sealed" : "open"} type", (tester) async {
      await open(
        tester,
        _gift(
          kinds: const ["Plain", "Ticket"],
          item: _itemOf("Ticket", "Ferry"),
          sealed: sealed,
        ),
      );
      answer({"UseHeld": _itemOf("Plain", "Cake")});
      expect(find.text("Admits one"), findsOneWidget);
      expect(find.text("Plain"), findsOneWidget);

      await panel.activateWithKeyboard(find.text("Use held item"));
      await panel.settle();

      expect(read(_itemPlace), _itemOf("Plain", "Cake"));
      expect(find.text("Admits one"), findsNothing);
      expect(find.text("Use held item"), findsOneWidget);
      expect(panel.holdsFocus(find.text("Use held item")), isTrue);
    });
  }

  testWidgets("an empty field of a sealed type is filled in one press", (
    tester,
  ) async {
    await open(
      tester,
      _gift(
        kinds: const ["Plain", "Ticket"],
        item: skir.DataValue.unfilled,
        sealed: true,
      ),
    );
    answer({"UseHeld": _itemOf("Plain", "Cake")});

    await panel.activateWithKeyboard(find.text("Use held item"));
    await panel.settle();

    expect(read(_itemPlace), _itemOf("Plain", "Cake"));
  });

  testWidgets("an item inside another has the buttons too, for its own place", (
    tester,
  ) async {
    await open(
      tester,
      _gift(
        kinds: const ["Box", "Plain"],
        item: namedRecordOf(typeUse("Box"), {
          "content": namedRecordOf(typeUse("Box"), {
            "content": _itemOf("Plain", "Bread"),
          }),
        }),
      ),
    );
    final asked = answer({"UseHeld": _itemOf("Plain", "Cake")});
    expect(find.text("Use held item"), findsNWidgets(3));

    await panel.activateWithKeyboard(find.text("Use held item").last);
    await panel.settle();

    final inner = valueAt("gift", ["item", "value", "content", "content"]);
    expect(asked, [inner]);
    expect(read(inner), _itemOf("Plain", "Cake"));
  });

  testWidgets("a field of one kind alone has the buttons and no choice", (
    tester,
  ) async {
    await open(
      tester,
      _gift(
        kinds: const ["Plain", "Ticket"],
        item: _itemOf("Plain", "Bread"),
        takes: "Plain",
      ),
    );
    answer({"UseHeld": _itemOf("Plain", "Cake")});
    expect(find.text("Ticket"), findsNothing);

    await panel.activateWithKeyboard(find.text("Use held item"));
    await panel.settle();
    expect(read(_itemPlace), _itemOf("Plain", "Cake"));
    await panel.field("Title").submit("Bun");
    expect(read(_itemPlace), _itemOf("Plain", "Bun"));
  });

  testWidgets("a kind the server cannot make refuses the button and says why", (
    tester,
  ) async {
    await open(
      tester,
      _gift(
        kinds: const ["Box", "Plain"],
        item: namedRecordOf(typeUse("Box"), {
          "content": _itemOf("Plain", "Bread"),
        }),
        takes: "Box",
      ),
    );
    final asked = answer({"UseHeld": _itemOf("Plain", "Cake")});

    expect(
      find.tooltip("This field takes another kind of value"),
      findsOneWidget,
    );
    await tester.tap(find.text("Use held item").first, warnIfMissed: false);
    await panel.settle();
    expect(asked, isEmpty);
  });

  testWidgets("a waiting button says so, keeps the focus and asks once", (
    tester,
  ) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
    );
    for (final (button, event, x) in [
      (_button("Use position"), "UseSpot", 8.0),
      (_button("Use targeted block"), "UseTargetedSpot", 9.0),
    ]) {
      final server = Completer<void>();
      final asked = answer({event: _at(x)}, after: server.future);

      await panel.activateWithKeyboard(button);
      await panel.eventually(() => expect(waits(button), isTrue));
      expect(panel.holdsFocus(button), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();

      server.complete();
      await panel.settle();
      expect(asked, [_spotPlace]);
      expect(read(_spotPlace), _at(x));
      expect(waits(button), isFalse);
      expect(panel.holdsFocus(button), isTrue);
    }
  });

  testWidgets("a button whose server gave nothing asks anew when pressed "
      "again", (tester) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
    );
    final engines = panel.world.requireEngines;
    for (final (button, event, x) in [
      (find.text("Use position"), "UseSpot", 8.0),
      (find.tooltip("Use targeted block"), "UseTargetedSpot", 9.0),
    ]) {
      final before = read(_spotPlace);
      final keys = <String>[];
      engines.answerEdit = (edit) {
        keys.add(edit.ask.key);
        return skir.FieldEditOutcome.createUnavailable(
          code: "left",
          message: "Nobody is there for $event",
        );
      };
      await panel.activateWithKeyboard(button);
      await panel.settle();
      expect(find.textContaining("Nobody is there for $event"), findsWidgets);
      expect(read(_spotPlace), before);
      expect(waits(button), isFalse);
      expect(panel.holdsFocus(button), isTrue);

      answer({event: _at(x)});
      final fill = engines.answerEdit!;
      engines.answerEdit = (edit) {
        keys.add(edit.ask.key);
        return fill(edit);
      };
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await panel.settle();
      expect(read(_spotPlace), _at(x));
      expect(keys.toSet(), hasLength(2));
    }
  });

  testWidgets("a fill that ends after its editor closed can be taken back", (
    tester,
  ) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
    );
    final server = Completer<void>();
    answer({"UseSpot": _at(8)}, after: server.future);
    final realm = panel.world.requireRealm;
    skir.DataValue saved() => (realm.document.read(
      _spotPlace,
    ) as PortablePathValue<skir.DataValue>).value;

    await panel.activateWithKeyboard(find.text("Use position"));
    await panel.closeAbove();
    expect(find.text("Use position"), findsNothing);
    expect(saved(), _at(1));

    server.complete();
    await panel.settle();
    expect(saved(), _at(8));

    await panel.undoLastFill();
    expect(saved(), _at(1));
  });

  Finder inDialog(Finder control) =>
      find.descendant(of: find.byType(AlertDialog), matching: control);

  testWidgets("a server fills the override itself, and its open draft follows "
      "until the user changes it", (tester) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
      configures: "spot",
    );
    final asked = answer({"UseSpot": _at(8)});
    await panel.tapOn(find.tooltip("Change Spot"));
    final button = inDialog(find.text("Use position"));

    await panel.activateWithKeyboard(button);
    await panel.settle();
    expect(asked, [_spotPlace]);
    expect(read(_spotPlace), _at(8));
    expect(double.parse(panel.field("X").value), 8);
    expect(panel.holdsFocus(button), isTrue);

    await panel.undoLastFill();
    expect(read(_spotPlace), _at(1));
    expect(double.parse(panel.field("X").value), 1);

    await panel.field("X").submit("5");
    await panel.activateWithKeyboard(button);
    await panel.settle();
    expect(asked, [_spotPlace]);
    expect(read(_spotPlace), _at(1));
    expect(double.parse(panel.field("X").value), 5);
    expect(
      inDialog(find.textContaining("You changed this value")),
      findsWidgets,
    );
  });

  testWidgets("a field without an override of its own has nothing to fill", (
    tester,
  ) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
      configures: "spot",
      overridden: false,
    );
    final asked = answer({"UseSpot": _at(8)});
    await panel.tapOn(find.tooltip("Set Spot here"));

    expect(
      inDialog(find.tooltip("Only a field of a saved resource can be filled")),
      findsOneWidget,
    );
    await tester.tap(inDialog(find.text("Use position")), warnIfMissed: false);
    await panel.settle();
    expect(asked, isEmpty);
    expect(read(_spotPlace), _at(1));
  });

  testWidgets("an override refuses a kind of value it does not take", (
    tester,
  ) async {
    await open(
      tester,
      _gift(
        kinds: const ["Box", "Plain"],
        item: namedRecordOf(typeUse("Box"), {
          "content": _itemOf("Plain", "Bread"),
        }),
        takes: "Box",
      ),
      configures: "item",
    );
    await panel.tapOn(find.tooltip("Change Item"));

    expect(
      inDialog(find.tooltip("This field takes another kind of value")),
      findsOneWidget,
    );
    expect(inDialog(find.text("Use held item")), findsNWidgets(2));
  });

  testWidgets("the only kind is edited without choosing it", (tester) async {
    await open(
      tester,
      _gift(kinds: const ["Plain"], item: _itemOf("Plain", "Bread")),
    );

    expect(find.text("Plain"), findsNothing);
    await panel.field("Title").submit("Cake");
    expect(read(_itemPlace), _itemOf("Plain", "Cake"));
  });
}

/// The button itself, whose label is drawn letter by letter while it works.
Finder _button(String name) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is Button && widget.label == name,
  ),
  matching: find.byType(GestureDetector),
);
