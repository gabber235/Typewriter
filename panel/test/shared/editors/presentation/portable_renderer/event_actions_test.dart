import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final event = skir.TypeDefinitionId(
    typeId: skir.TypeId.createQualified(namespace: "test", name: "Said"),
    revision: 1,
  );
  final target = skir.ExpressionBindingId(value: "context:host.target");
  final steve = skir.PrincipalId(kind: "minecraft", id: "steve");

  skir.PresentationContextInput chosenPlayer() => skir.PresentationContextInput(
    binding: skir.BindingDeclaration(
      id: target,
      type: skir.TypeTemplate.createNamed(
        definition: EnginePrincipalValue.protagonistType.definition,
        arguments: const [],
      ),
    ),
    source: skir.PresentationContextSource.wrapHost(
      skir.HostContextInput.targetProtagonist,
    ),
  );

  skir.EditorAction sayHello() => skir.EditorAction.createEmit(
    event: event,
    fields: [
      skir.EmitFieldValue(
        name: "player",
        value: skir.ExpressionNode.createInput(
          binding: target,
          path: editorRootPath,
        ),
      ),
      skir.EmitFieldValue(name: "text", value: textLiteral("hello")),
    ],
  );

  skir.PresentationNode button() => presentationNode(
    "say",
    skir.PresentationElement.createButton(
      label: textLiteral("Say hello"),
      icon: null,
      appearance: null,
      action: sayHello(),
      secondary: const [],
      consequence: null,
    ),
  );

  skir.PresentationMaterial material([skir.PresentationNode? root]) =>
      (typeMaterial(
              skir.PresentationId(namespace: "test", name: "say"),
              event,
              skir.PresentationRole.inspector,
              root ?? button(),
            ).toMutable()
            ..dependencies =
                (skir.PresentationDependencies.defaultInstance.toMutable()
                      ..contextInputs = [chosenPlayer()])
                    .toFrozen())
          .toFrozen();

  testWidgets(
    "an event action waits for a chosen player and then sends their event once",
    (tester) async {
      final answer = Completer<PortablePresentationWriteResult>();
      final sent = <skir.DataValue>[];
      final said = <String>[];
      final chosen = ValueNotifier(HostContext.empty);
      addTearDown(chosen.dispose);
      final host = BoundPresentationHost(
        catalog: CheckedEditorCatalog(compiledSdkControlCatalog),
        root: button,
        bindings: const [],
        material: material(),
        readOnly: true,
        budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
        capabilities: PortablePresentationCapabilities(
          emitEvent: (event) {
            sent.add(event);
            return answer.future;
          },
          watchEvent: (_) => Stream.value(const ActionAvailability.available()),
        ),
      );
      addTearDown(host.dispose);
      final panel = await tester.showComponent(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: chosen,
            builder: (context, hostContext, _) => PortablePresentationRenderer(
              host: host,
              hostContext: hostContext,
              onStatus: said.add,
            ),
          ),
        ),
      );

      expect(find.byTooltip("Choose a player first"), findsOneWidget);
      await tester.tap(find.text("Say hello"), warnIfMissed: false);
      expect(sent, isEmpty);

      chosen.value = HostContext(targetProtagonist: steve);
      await panel.settle();
      expect(find.byTooltip("Choose a player first"), findsNothing);
      await panel.activateWithKeyboard(find.text("Say hello"));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      final fields =
          ((sent.single as skir.DataValue_namedWrapper).value.payload
                  as skir.DataValue_recordWrapper)
              .value
              .fields;
      expect(fields.first.value, steve.toProtagonistValue());
      expect(fields.last.value, skir.DataValue.wrapStringValue("hello"));

      answer.complete(
        const PortablePresentationWriteResult.applied(message: "Done"),
      );
      await panel.settle();
      expect(said, ["Done"]);

      await panel.activateWithKeyboard(find.text("Say hello"));
      expect(sent, hasLength(2));
    },
  );

  /// Each control that can send an event, with what a user activates.
  final controls = {
    "button": (button(), find.text("Say hello")),
    "icon button": (
      presentationNode(
        "say",
        skir.PresentationElement.createIconButton(
          icon: textLiteral("material-symbols:chat"),
          semanticLabel: textLiteral("Say hello"),
          appearance: null,
          action: sayHello(),
          consequence: null,
        ),
      ),
      find.byType(Button),
    ),
    "header action": (
      (presentationColumn("say", const []).toMutable()
            ..header =
                (skir.PresentationHeader.defaultInstance.toMutable()
                      ..title = skir.PresentationHeaderTitle.wrapText(
                        textLiteral("Steve"),
                      )
                      ..items = [
                        skir.HeaderItem.wrapButton(
                          (skir.HeaderButtonItem.defaultInstance.toMutable()
                                ..label = textLiteral("Say hello")
                                ..placement = skir.HeaderActionPlacement.end
                                ..action = sayHello())
                              .toFrozen(),
                        ),
                      ])
                    .toFrozen())
          .toFrozen(),
      find.text("Say hello"),
    ),
    "menu item": (
      presentationNode(
        "say",
        skir.PresentationElement.createMenu(
          label: textLiteral("More"),
          items: [
            (skir.MenuItem.defaultInstance.toMutable()
                  ..itemId = "say"
                  ..label = textLiteral("Say hello")
                  ..action = sayHello())
                .toFrozen(),
          ],
          appearance: null,
          popup: null,
        ),
      ),
      find.text("Say hello"),
    ),
  };

  for (final MapEntry(key: name, value: (node, control)) in controls.entries) {
    testWidgets("a $name says why its event cannot be sent and recovers", (
      tester,
    ) async {
      final emitted = <skir.EmitEventRequest>[];
      var answer = Completer<skir.EmitEventResponse>();
      final events = EngineEvents(
        tab: "tab-1",
        lost: () => false,
        request: (request) async {
          if (request is skir.EmitEventRequest_checkWrapper) {
            return answer.future;
          }
          emitted.add(request);
          return skir.EmitEventResponse.notHandled;
        },
      );
      addTearDown(events.dispose);
      final host = BoundPresentationHost(
        catalog: CheckedEditorCatalog(compiledSdkControlCatalog),
        root: () => node,
        bindings: const [],
        material: material(node),
        readOnly: name != "menu item",
        budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
        capabilities: PortablePresentationCapabilities(
          emitEvent: (event) async =>
              (await events.send(event)).toWriteResult(),
          watchEvent: events.watch,
        ),
      );
      addTearDown(host.dispose);
      await tester.showComponent(
        Scaffold(
          body: PortablePresentationRenderer(
            host: host,
            hostContext: HostContext(targetProtagonist: steve),
          ),
        ),
      );
      if (name == "menu item") {
        await tester.tap(find.byTooltip("More"));
        await tester.pump();
        // The menu grows open, and a press beside it would close it.
        await tester.pump(const Duration(milliseconds: 500));
      }
      // A menu item shows its reason below its name, any other control as its
      // tooltip.
      Finder says(String reason) => name == "menu item"
          ? find.text(reason)
          : find.byTooltip(RegExp(RegExp.escape(reason)));
      Future<void> refused(String reason) async {
        await tester.pump();
        expect(says(reason), findsWidgets);
        await tester.tap(control, warnIfMissed: false);
        await tester.pump();
        expect(emitted, isEmpty);
      }

      Future<void> answered(skir.EventAvailability availability) async {
        answer.complete(skir.EmitEventResponse.wrapChecked(availability));
        await tester.pump();
        answer = Completer();
      }

      await refused("Checking whether this can be done");

      await answered(
        skir.EventAvailability.wrapRefused(skir.EmitRefusal.notPermitted),
      );
      await refused("You may not do this to that player");

      await tester.pump(const Duration(seconds: 6));
      answer.completeError(
        const NatsClientException(
          kind: NatsFailureKind.noResponders,
          message: "nobody",
        ),
      );
      await tester.pump();
      answer = Completer();
      await refused("No game server can be reached");

      await tester.pump(const Duration(seconds: 6));
      await answered(skir.EventAvailability.available);
      await tester.pump();
      expect(says("No game server can be reached"), findsNothing);
      await tester.tap(control);
      await tester.pump();
      expect(emitted, isNotEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  final place = valueAt("resource:1", ["title"]);

  /// Asks a server for the title.
  skir.EditorAction askName() => skir.EditorAction.createEmit(
    event: event,
    fields: [
      skir.EmitFieldValue(
        name: "into",
        value: skir.ExpressionNode.wrapLiteral(
          place.toBoundPath(skir.TypeUse.wrapScalar(skir.ScalarKind.text)),
        ),
      ),
    ],
  );

  Future<(PanelDriver, List<skir.ValueLocation>, List<skir.DataValue>)> asking(
    WidgetTester tester, {
    bool readOnly = false,
  }) async {
    final filled = <skir.ValueLocation>[];
    final sent = <skir.DataValue>[];
    final node = presentationNode(
      "ask",
      skir.PresentationElement.createButton(
        label: textLiteral("Use name"),
        icon: null,
        appearance: null,
        action: askName(),
        secondary: [
          skir.SecondaryAction(
            actionId: "say",
            icon: textLiteral("material-symbols:chat"),
            label: textLiteral("Say hello"),
            action: sayHello(),
            consequence: null,
          ),
        ],
        consequence: null,
      ),
    );
    final host = BoundPresentationHost(
      catalog: CheckedEditorCatalog(compiledSdkControlCatalog),
      root: () => node,
      bindings: const [],
      material: material(node),
      readOnly: readOnly,
      budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
      capabilities: PortablePresentationCapabilities(
        emitEvent: (event) async {
          sent.add(event);
          return const PortablePresentationWriteResult.applied();
        },
        fillField: (event, into) async {
          filled.add(into);
          return const PortablePresentationWriteResult.applied();
        },
        watchEvent: (_) => Stream.value(const ActionAvailability.available()),
      ),
    );
    addTearDown(host.dispose);
    final panel = await tester.showComponent(
      Scaffold(
        body: PortablePresentationRenderer(
          host: host,
          hostContext: HostContext(targetProtagonist: steve),
        ),
      ),
    );
    await panel.settle();
    return (panel, filled, sent);
  }

  testWidgets("an event that names a field fills it, and the action beside it "
      "runs on its own", (tester) async {
    final (panel, filled, sent) = await asking(tester);

    await panel.activateWithKeyboard(find.text("Use name"));
    await panel.settle();
    expect(filled, [place]);
    expect(sent, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();
    expect(filled, [place]);
    expect(sent, hasLength(1));
  });

  testWidgets("a read only editor sends events but fills no field", (
    tester,
  ) async {
    final (panel, filled, sent) = await asking(tester, readOnly: true);

    expect(find.byTooltip("This field cannot be changed here"), findsOneWidget);
    await tester.tap(find.text("Use name"), warnIfMissed: false);
    await tester.tap(find.byTooltip("Say hello"));
    await panel.settle();
    expect(filled, isEmpty);
    expect(sent, hasLength(1));
  });
}
