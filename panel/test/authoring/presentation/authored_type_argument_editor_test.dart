import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The open Page, the concrete Sequence, Static, Scene and Manifest
/// pages refining it, and an unrelated type.
final _pageKinds = authoredCatalog([
  declaredRecord("Page", open: true),
  for (final (kind, icon, argb) in [
    ("Sequence", "account-tree", 0xff2196f3),
    ("Static", "push-pin", 0xff673ab7),
    ("Scene", "movie", 0xffff9800),
    ("Manifest", "schema", 0xff4caf50),
  ])
    declaredRecord(
      "${kind}Page",
      parents: ["Page"],
      display: typeDisplay(
        kind,
        description: "$kind page",
        icon: "material-symbols:$icon",
        argb: argb,
      ),
    ),
  declaredRecord("Unrelated"),
], generation: "catalog:resources");

/// Rewards, and CoinReward, a concrete Reward.
final _rewards = [
  declaredRecord("Reward"),
  declaredRecord("CoinReward", parents: ["Reward"]),
];

/// The generic Variable of one parameter T bounded by Reward.
final _variableOfReward = authoredCatalog([
  declaredRecord(
    "Variable",
    parameters: {
      "T": ["Reward"],
    },
  ),
  ..._rewards,
]);

void main() {
  testWidgets("chooses only concrete resource descendants", (tester) async {
    final (chooser, picked) = await TypeChooserDriver.openConcrete(
      tester,
      "Create page",
      expected: testTypeId("Page"),
      catalog: _pageKinds,
    );

    expect(find.text("Choose what to create"), findsOneWidget);
    expect(find.text("Page"), findsNothing);
    expect(find.text("Unrelated"), findsNothing);
    expect(find.text("Sequence"), findsOneWidget);
    expect(find.text("Static"), findsOneWidget);
    expect(find.text("Scene"), findsOneWidget);
    expect(find.text("Manifest"), findsOneWidget);
    expect(find.text("Sequence page"), findsOneWidget);

    await chooser.search("manifest");
    expect(find.text("Sequence"), findsNothing);
    expect(find.text("Manifest"), findsOneWidget);
    expect(find.text("Continue"), findsNothing);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final complete =
        switch (picked.result) {
          final selection? => _pageKinds.completeUse(selection),
          null => null,
        } ??
        (throw TestFailure("Expected a complete resource selection"));
    expect(complete.definition, testTypeId("ManifestPage"));
  });

  testWidgets("shows no matches and Escape cancels type search", (
    tester,
  ) async {
    final (chooser, picked) = await TypeChooserDriver.openConcrete(
      tester,
      "Create page",
      expected: testTypeId("Page"),
      catalog: _pageKinds,
    );
    await chooser.search("missing page kind");
    expect(find.textContaining("No results"), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PaletteContent), findsNothing);
    expect(picked.result, isNull);
  });

  testWidgets("searches scalar arguments and composes a nullable generic", (
    tester,
  ) async {
    final catalog = authoredCatalog([
      declaredRecord("List", parameters: {"T": []}),
      ..._rewards,
    ]);
    skir.TypeUse? selected;

    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Builder(
          builder: (context) => Button(
            label: "Choose payload",
            strength: ButtonStrength.solid,
            onPressed: () async {
              selected = await showTypeUsePicker(
                context,
                title: "Choose payload type",
                catalog: catalog,
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text("Choose payload"));
    await tester.pumpAndSettle();
    final chooser = TypeChooserDriver(tester);
    await chooser.search("List");
    await tester.tap(find.text("List<not chosen>"));
    await tester.pumpAndSettle();

    expect(find.text("Choose payload type"), findsOneWidget);
    await tester.tap(find.text("Kind of value: Choose"));
    await tester.pumpAndSettle();
    await chooser.search("Text");
    expect(chooser.result("Text"), findsOneWidget);
    expect(chooser.result("Text or empty"), findsOneWidget);
    await tester.tap(chooser.result("Text"));
    await tester.pumpAndSettle();

    await tester.tap(find.text("May be left empty"));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, "Choose"));
    await tester.pumpAndSettle();

    final nullable = switch (selected) {
      skir.TypeUse_nullableWrapper(:final value) => value.value,
      _ => throw TestFailure("Expected a nullable type"),
    };
    final named = switch (nullable) {
      skir.TypeUse_namedWrapper(:final value) => value,
      _ => throw TestFailure("Expected a named generic type"),
    };
    expect(named.definition, testTypeId("List"));
    expect(named.arguments, [skir.TypeUse.wrapScalar(skir.ScalarKind.text)]);
  });

  testWidgets("composes arguments and confirms the Realm repair preview", (
    tester,
  ) async {
    skir.TypeSelection? requested;
    skir.TypeArgumentChangePreview? committed;
    String? status;

    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: AuthoredTypeArgumentEditor(
            selection: selectionOfDefinition(testTypeId("Variable")),
            catalog: _variableOfReward,
            preview: (next) async {
              requested = next;
              return readyTypeArgumentPreview(
                _variableOfReward,
                next,
                cleared: [
                  skir.ValueLocation(
                    resource: skir.ResourceId(value: "variable:1"),
                    path: skir.ValuePath(
                      segments: [skir.PathSegment.createField(name: "value")],
                    ),
                  ),
                ],
              );
            },
            commit: (preview) async {
              committed = preview;
              return const EditStageResult.staged(EditGroupId(1));
            },
            onStatus: (value) => status = value,
          ),
        ),
      ),
    );

    expect(find.textContaining("appear once it is chosen"), findsOne);
    await tester.tap(find.text("Choose"));
    await tester.pumpAndSettle();

    await TypeChooserDriver(tester).choose("CoinReward");

    await tester.tap(find.widgetWithText(Button, "See what changes"));
    await tester.pumpAndSettle();

    final complete =
        switch (requested) {
          final selection? => _variableOfReward.completeUse(selection),
          null => null,
        } ??
        (throw TestFailure("Expected a complete selection"));
    expect(complete.definition, testTypeId("Variable"));
    expect(
      (complete.arguments.single as skir.TypeUse_namedWrapper).value.definition,
      testTypeId("CoinReward"),
    );
    expect(find.textContaining("become empty: Value."), findsOne);

    await tester.tap(find.widgetWithText(Button, "Change it"));
    await tester.pumpAndSettle();

    expect(committed?.next, requested);
    expect(status, "Kind changed");
  });

  testWidgets("a kind change the Realm rejects shows the refusal", (
    tester,
  ) async {
    var committed = false;
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: AuthoredTypeArgumentEditor(
            selection: selectionOfDefinition(testTypeId("Variable")),
            catalog: _variableOfReward,
            preview: (_) async =>
                skir.PreviewTypeArgumentChangeResponse.wrapRejectedError([
                  (skir.ValueProblem.defaultInstance.toMutable()
                        ..code = "reward_amount_in_use")
                      .toFrozen(),
                ]),
            commit: (_) async {
              committed = true;
              return const EditStageResult.unchanged();
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text("Choose"));
    await tester.pumpAndSettle();
    await TypeChooserDriver(tester).choose("CoinReward");
    await tester.tap(find.widgetWithText(Button, "See what changes"));
    await tester.pumpAndSettle();

    expect(find.text("reward_amount_in_use"), findsOneWidget);
    expect(committed, isFalse);
  });

  testWidgets("persists one chosen argument while another stays Unfilled", (
    tester,
  ) async {
    final catalog = authoredCatalog([
      declaredRecord(
        "Variable",
        parameters: {
          "T": ["Reward"],
          "U": ["Reward"],
        },
      ),
      ..._rewards,
    ]);
    final editor = await TypeArgumentEditorDriver.show(
      tester,
      selection: selectionOfDefinition(testTypeId("Variable")),
      catalog: catalog,
    );

    await editor.chooseNext("CoinReward");
    await editor.review();

    final pending = switch (editor.requested) {
      final selection? when catalog.completeUse(selection) == null => selection,
      _ => throw TestFailure("Expected a pending selection"),
    };
    expect(pending.definition, testTypeId("Variable"));
    expect(pending.chosenAt(0), isNotNull);
    expect(pending.chosenAt(1), isNull);
    expect(find.text("Choose"), findsOneWidget);
  });

  testWidgets("a derived parameter gets no row and never counts as unfilled", (
    tester,
  ) async {
    final editor = await TypeArgumentEditorDriver.show(
      tester,
      selection: selectionOfDefinition(testTypeId("Variable")),
      catalog: authoredCatalog([
        declaredRecord(
          "Variable",
          parameters: {
            "T": ["Reward"],
            "Bound": [],
          },
          derived: {"Bound"},
        ),
        ..._rewards,
      ]),
    );

    expect(find.text("Kind of value"), findsOne);
    expect(find.text("Bound"), findsNothing);
    await editor.chooseNext("CoinReward");

    expect(find.textContaining("appear once it is chosen"), findsNothing);
    await editor.review();
    expect(editor.requested?.arguments.map((argument) => argument.parameter), [
      0,
    ]);
  });

  testWidgets(
    "a type use offers no generic with a derived parameter, since no owner computes it",
    (tester) async {
      final catalog = authoredCatalog([
        declaredRecord(
          "Keyed",
          parameters: {"T": [], "Bound": []},
          derived: {"Bound"},
        ),
        declaredRecord("List", parameters: {"T": []}),
      ]);

      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Builder(
            builder: (context) => Button(
              label: "Choose payload",
              strength: ButtonStrength.solid,
              onPressed: () => showTypeUsePicker(
                context,
                title: "Choose payload type",
                catalog: catalog,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text("Choose payload"));
      await tester.pumpAndSettle();
      final chooser = TypeChooserDriver(tester);

      await chooser.search("Keyed");
      expect(chooser.result("Keyed<not chosen>"), findsNothing);
      await chooser.search("List");
      expect(chooser.result("List<not chosen>"), findsOneWidget);
    },
  );
}
