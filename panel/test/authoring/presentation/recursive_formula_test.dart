import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _number = skir.TypeUse.wrapScalar(
  skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour),
);
final _spot = skir.TypeUse.wrapNamed(typeUse("Spot"));
final _yaw = valueAt("teleport", ["spot", "value", "yaw"]);
final _condition = valueAt("teleport", ["condition"]);
final _turns = valueAt("teleport", ["spot", "value", "turns"]);
final _first = skir.ItemId(value: "first");
final _second = skir.ItemId(value: "second");

/// A teleport of a plain `speed` to a `Var` spot, holding [yaw] and [turns],
/// under a `condition` that is a function nobody wrote yet.
AuthoringDocument _teleport({
  skir.DataValue? yaw,
  List<skir.ListItem> turns = const [],
}) {
  final teleport = typeUse("Teleport");
  final descriptor = inspectorDescriptor("teleport", teleport.definition);
  final types = [
    ...formulaTypes,
    declaredCollection("Turns", _number.portableTemplate),
    declaredRecord(
      "Spot",
      fields: {"yaw": _number.portableTemplate, "turns": "Turns"},
    ),
    declaredRecord(
      "Teleport",
      fields: {
        "speed": _number.portableTemplate,
        "spot": skir.TypeUse.wrapNamed(chainVar(_spot)).portableTemplate,
        "condition": skir.TypeUse.createFunction(
          context: const [],
          parameters: [skir.FunctionParameterUse(name: "yaw", type: _number)],
          result: skir.TypeUse.wrapScalar(skir.ScalarKind.boolean),
        ).portableTemplate,
      },
    ),
  ];
  // A finding shows only when it was checked against this same catalog.
  final generation = realmDocument().generation.value;
  final catalog = CheckedEditorCatalog(
    (authoredCatalog(types, generation: generation).snapshot.toMutable()
          ..presentations = [descriptor]
          ..presentationMaterials = [
            inspectorMaterial(descriptor, [
              presentationNode(
                "remaining",
                skir.PresentationElement.wrapRemainingFields(
                  skir.RemainingFieldsElement.defaultInstance,
                ),
              ),
            ]),
          ])
        .toFrozen(),
  );
  return authoredDoc([
    authoredRecord("teleport", {
      "speed": skir.DataValue.wrapFloat(1),
      "condition": skir.DataValue.unfilled,
      "spot": plainChainVar(
        _spot,
        namedRecordOf(typeUse("Spot"), {
          "yaw": yaw ?? skir.DataValue.wrapFloat(90),
          "turns": skir.DataValue.createNamed(
            actualType: typeUse("Turns"),
            payload: skir.DataValue.createListValue(items: turns),
          ),
        }),
      ),
    }, type: teleport),
  ], catalog: catalog).document;
}

Future<RealmEditing> _inspect(PanelDriver panel) async {
  final workspace = await panel.openEditing();
  await panel.showAbove(
    Scaffold(
      body: SingleChildScrollView(
        child: AuthoredResourceInspection(
          resource: _yaw.resource,
          workspace: workspace,
          commands: panel.world.requireRealm.commands,
          commitPolicy: EditorCommitPolicy.applyResource,
        ),
      ),
    ),
  );
  await panel.settle();
  return workspace;
}

void main() {
  testWidgets("a yaw below a Var is computed and given a value again", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(_teleport()));
    final workspace = await _inspect(panel);
    skir.DataValue? yaw() => switch (workspace.document.read(_yaw)) {
      PortablePathValue(:final value) => value,
      _ => null,
    };
    expect(find.tooltip("Use a formula for spot"), findsOneWidget);
    expect(find.tooltip("Use a formula for speed"), findsNothing);

    await panel.activateWithKeyboard(find.tooltip("Use a formula for yaw"));
    await panel.settle();
    expect(panel.holdsFocus(find.tooltip("Use a value for yaw")), isTrue);
    await panel.field("yaw formula").submit("chain * 90");
    expect(yaw(), chainFormula(_number, "chain * 90"));

    await panel.tapOn(find.tooltip("Use a value for yaw"));
    expect(yaw(), skir.DataValue.unfilled);
    await panel.field("yaw").submit("45");
    expect(yaw(), skir.DataValue.wrapFloat(45));
  });

  testWidgets("a function is always edited as a formula", (tester) async {
    final panel = await tester.pumpPanel(adaServing(_teleport()));
    final workspace = await _inspect(panel);
    expect(find.tooltip("Use a formula for condition"), findsNothing);

    await panel.field("condition formula").submit("yaw > 90");
    await panel.field("condition formula").submit("yaw > 180");

    expect(
      workspace.document.read(_condition),
      PortablePathValue(formulaOf(textValue("yaw > 180"))),
    );
  });

  testWidgets("a formula moves with its row and is still edited there", (
    tester,
  ) async {
    final second = skir.ListItem(
      id: _second,
      value: skir.DataValue.wrapFloat(2),
    );
    final panel = await tester.pumpPanel(
      adaServing(
        _teleport(
          turns: [
            skir.ListItem(id: _first, value: chainFormula(_number, "chain")),
            second,
          ],
        ),
      ),
    );
    final workspace = await _inspect(panel);

    await tester.tap(find.tooltip("Reorder item 1"));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await panel.settle();
    await panel.field("Formula").submit("chain + 1");

    final stored =
        workspace.document.read(_turns) as PortablePathValue<skir.DataValue>;
    expect(stored.value.authoredItems, [
      second,
      skir.ListItem(id: _first, value: chainFormula(_number, "chain + 1")),
    ]);
  });

  testWidgets("a finding on a formula shows at the part it gives", (
    tester,
  ) async {
    final finding = realmDiagnostic(
      "unknown",
      skir.ValueLocation(
        resource: _yaw.resource,
        path: skir.ValuePath(
          segments: [
            ..._yaw.path.segments,
            skir.PathSegment.createField(name: "formula"),
          ],
        ),
      ),
      message: "Nothing here is called turn",
    );
    final panel = await tester.pumpPanel([
      ...adaServing(_teleport(yaw: chainFormula(_number, "turn"))),
      publication(
        PublicationObservation.available(
          skir.PublicationView(
            id: skir.PublicationViewId(value: "checking"),
            status: skir.PublicationStatus.createChecking(
              baseline: skir.PublicationBaseline.initial,
              findings: [findingSet(finding)],
            ),
          ),
        ),
      ),
    ]);
    await _inspect(panel);

    final message = find.text("Nothing here is called turn");
    expect(message, findsOneWidget);
    expect(
      tester.getTopLeft(message).dy,
      greaterThan(panel.field("yaw formula").rect.top),
    );
    expect(
      tester.getTopLeft(message).dy,
      lessThan(tester.getTopLeft(find.text("turns")).dy),
    );
  });
}
