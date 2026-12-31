import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const label = "Reset progress";
  const outcome = "Every player starts over.";

  skir.Consequence consequence(
    skir.Recovery recovery, {
    String? readFirst,
    skir.ExpressionNode? told,
  }) => skir.Consequence(
    outcome: told ?? textLiteral(outcome),
    recovery: recovery,
    readFirst: readFirst == null ? null : textLiteral(readFirst),
  );

  final action = skir.EditorAction.createNavigate(
    resource: textLiteral("book:route"),
    mode: skir.ResourceNavigationMode.reveal,
  );

  /// Everything an extension can offer to press, each called [label].
  final controls = <String, skir.PresentationNode Function(skir.Consequence?)>{
    "button": (consequence) => presentationNode(
      "reset",
      skir.PresentationElement.createButton(
        label: textLiteral(label),
        icon: null,
        appearance: null,
        action: action,
        consequence: consequence,
        secondary: const [],
      ),
    ),
    "icon button": (consequence) => presentationNode(
      "reset",
      skir.PresentationElement.createIconButton(
        icon: textLiteral("mdi:restart"),
        semanticLabel: textLiteral(label),
        appearance: null,
        action: action,
        consequence: consequence,
      ),
    ),
    "header action": (consequence) =>
        (presentationColumn("reset", const []).toMutable()
              ..header =
                  (skir.PresentationHeader.defaultInstance.toMutable()
                        ..title = skir.PresentationHeaderTitle.wrapText(
                          textLiteral("Steve"),
                        )
                        ..items = [
                          skir.HeaderItem.wrapButton(
                            (skir.HeaderButtonItem.defaultInstance.toMutable()
                                  ..label = textLiteral(label)
                                  ..placement = skir.HeaderActionPlacement.end
                                  ..action = action
                                  ..consequence = consequence)
                                .toFrozen(),
                          ),
                        ])
                      .toFrozen())
            .toFrozen(),
    "header toggle": (consequence) =>
        (presentationColumn("reset", const []).toMutable()
              ..header =
                  (skir.PresentationHeader.defaultInstance.toMutable()
                        ..title = skir.PresentationHeaderTitle.wrapText(
                          textLiteral("Steve"),
                        )
                        ..items = [
                          skir.HeaderItem.wrapBooleanToggle(
                            (skir.HeaderBooleanToggleItem.defaultInstance
                                    .toMutable()
                                  ..label = textLiteral(label)
                                  ..checked = literalExpression(
                                    skir.DataValue.wrapBoolean(true),
                                  )
                                  ..placement = skir.HeaderActionPlacement.end
                                  ..action = action
                                  ..consequence = consequence)
                                .toFrozen(),
                          ),
                        ])
                      .toFrozen())
            .toFrozen(),
    "menu item": (consequence) => presentationNode(
      "reset",
      skir.PresentationElement.createMenu(
        label: textLiteral("More"),
        items: [
          (skir.MenuItem.defaultInstance.toMutable()
                ..itemId = "reset"
                ..label = textLiteral(label)
                ..action = action
                ..consequence = consequence)
              .toFrozen(),
        ],
        appearance: null,
        popup: null,
      ),
    ),
  };

  Future<(PanelDriver, List<skir.EditorAction>)> show(
    WidgetTester tester,
    skir.PresentationNode node,
  ) async {
    final ran = <skir.EditorAction>[];
    final host = BoundPresentationHost(
      catalog: CheckedEditorCatalog(skir.EditorCatalog.defaultInstance),
      root: () => node,
      bindings: const [],
      budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
      capabilities: PortablePresentationCapabilities(
        resourceAction: (action, context) async {
          ran.add(action);
          return const PortablePresentationWriteApplied();
        },
      ),
    );
    addTearDown(host.dispose);
    return (await tester.showPresentationHost(host), ran);
  }

  for (final MapEntry(key: name, value: build) in controls.entries) {
    Future<Finder> reach(PanelDriver panel, WidgetTester tester) async {
      if (name == "menu item") {
        await panel.tapOn(find.byType(Button));
        return find.text(label);
      }
      // A header has a button of its own, to fold it.
      return find.bySemanticsLabel(label);
    }

    testWidgets("a $name that destroys for good runs only once it was held", (
      tester,
    ) async {
      final (panel, ran) = await show(
        tester,
        build(consequence(skir.Recovery.never)),
      );
      final control = await reach(panel, tester);

      await tester.tap(control);
      await tester.watchFor(const Duration(milliseconds: 300));
      expect(ran, isEmpty);
      expect(find.text("$outcome This cannot be undone."), findsOneWidget);

      await tester.hold(control, weight: HoldWeight.permanent);
      await panel.settle();
      expect(ran, hasLength(1));
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets("a $name without a consequence runs at once", (tester) async {
      final (panel, ran) = await show(tester, build(null));

      await panel.tapOn(await reach(panel, tester));

      expect(ran, hasLength(1));
    });

    testWidgets("a $name that has to be read first asks in a dialog", (
      tester,
    ) async {
      final (panel, ran) = await show(
        tester,
        build(consequence(skir.Recovery.byHand, readFirst: "Read me")),
      );
      await panel.tapOn(await reach(panel, tester));
      expect(ran, isEmpty);
      expect(find.text("Read me"), findsOneWidget);

      final agree = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(Button, label),
      );
      await tester.tap(agree);
      await tester.watchFor(const Duration(milliseconds: 300));
      expect(ran, isEmpty);

      await tester.hold(agree);
      await panel.settle();
      expect(ran, hasLength(1));
      expect(find.text("Read me"), findsNothing);
    });
  }

  testWidgets("a button whose consequence cannot be told offers nothing", (
    tester,
  ) async {
    final (_, ran) = await show(
      tester,
      controls["button"]!(
        consequence(
          skir.Recovery.never,
          told: literalExpression(skir.DataValue.wrapBoolean(true)),
        ),
      ),
    );

    expect(find.byType(Button), findsNothing);
    expect(ran, isEmpty);
  });

  test("the less can come back, the longer a person holds", () {
    ActionConsequence of(skir.Recovery recovery) =>
        ActionConsequence(recovery, outcome: outcome);

    expect(of(skir.Recovery.undo).weight, HoldWeight.light);
    expect(of(skir.Recovery.byHand).weight, HoldWeight.heavy);
    expect(of(skir.Recovery.never).weight, HoldWeight.permanent);
    expect(of(skir.Recovery.unknown).weight, HoldWeight.permanent);
    expect(of(skir.Recovery.undo).told, "$outcome You can undo this.");
    expect(of(skir.Recovery.byHand).told, outcome);
    expect(
      const ActionConsequence(skir.Recovery.undo).told,
      "You can undo this.",
    );
  });
}
