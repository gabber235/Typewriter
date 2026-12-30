import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final playerName = skir.ExpressionBindingId(value: "context:host.name");
  final title = skir.BindingRef(
    bindingId: configuredValueBindingId,
    path: editorRootPath.field("title"),
  );

  /// Copies the name the panel shows for the chosen player.
  final copyName = skir.EditorAction.wrapLocal(
    skir.LocalEditorAction.createSetValue(
      target: title,
      value: skir.ExpressionNode.createInput(
        binding: playerName,
        path: editorRootPath,
      ),
    ),
  );

  /// Asks the server of the chosen player for their name.
  final askName = skir.EditorAction.createEmit(
    event: skir.TypeDefinitionId(
      typeId: skir.TypeId.createQualified(namespace: "test", name: "NameAsked"),
      revision: 1,
    ),
    fields: [
      skir.EmitFieldValue(
        name: "into",
        value: skir.ExpressionNode.createBoundPath(
          input: skir.ExpressionInput(
            binding: title.bindingId,
            path: title.path,
          ),
          type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
        ),
      ),
    ],
  );

  /// A saved title with a button that runs [action].
  AuthoredDraft titled({skir.EditorAction? action}) => AuthoredDraft.titled(
    contextInputs: [
      skir.PresentationContextInput(
        binding: skir.BindingDeclaration(
          id: playerName,
          type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
        ),
        source: skir.PresentationContextSource.wrapHost(
          skir.HostContextInput.targetName,
        ),
      ),
    ],
    inspectorLayout: presentationNode(
      "message.title",
      skir.PresentationElement.wrapChildren(
        skir.ChildrenElement.createColumn(
          children: [
            skir.AxisChild.wrapFixed(
              presentationNode("message.title.text", textInputElement(title)),
            ),
            skir.AxisChild.wrapFixed(
              presentationNode(
                "message.title.capture",
                skir.PresentationElement.createButton(
                  label: textLiteral("Use player name"),
                  icon: null,
                  appearance: null,
                  action: action ?? copyName,
                  secondary: const [],
                  consequence: null,
                ),
              ),
            ),
          ],
          layout: skir.AxisChildrenLayout.defaultInstance,
        ),
      ),
    ),
  );

  Future<(PanelDriver, RealmEditingBinding)> open(
    WidgetTester tester,
    AuthoredDraft fixture,
  ) async {
    final panel = await tester.pumpPanel([
      ...fixture.servedHeld,
      playersOnline(const ["Steve"]),
    ]);
    return (panel, await panel.editDraft(fixture));
  }

  Future<void> chooseSteve(PanelDriver panel) async {
    final scope = panel.world.requireRealm.scope;
    final players = await panel.loaded(onlinePlayersProvider(scope));
    panel.container
        .read(chosenPlayerProvider(scope).notifier)
        .choose(players.requireValue.single);
    await panel.settle();
  }

  String? titleOf(AuthoringDocument document, AuthoredDraft fixture) => document
      .resource(fixture.resource)
      ?.authoredField("title")
      ?.authoredString;

  testWidgets(
    "the editor supplies this tab and sends to the chosen connection",
    (tester) async {
      final (panel, _) = await open(tester, titled());
      await chooseSteve(panel);
      final scope = panel.world.requireRealm.scope;
      final target = panel.container.read(chosenTargetProvider(scope))!;
      final userId = panel.container.read(userIdProvider).requireValue!;
      final renderer = tester
          .widgetList<PortablePresentationRenderer>(
            find.ancestor(
              of: find.text("Use player name"),
              matching: find.byType(PortablePresentationRenderer),
            ),
          )
          .firstWhere((item) => item.host is AuthoredPresentationHost);
      final operation = EventEmitRouteNats(skir.EmitEventRequest.open)
          .operation(
            userId: userId,
            organizationId: scope.organizationId,
            realmId: scope.realmId,
          );
      final wave = skir.DataValue.wrapStringValue("wave");
      final checked = <skir.EmitEventRequest_Check>[];
      final sent = <skir.EmitEventRequest_Emit>[];
      panel.world.nats.registerHandler(operation.subject, (bytes) {
        final request = skir.EmitEventRequest.serializer.fromBytes(bytes);
        if (request case skir.EmitEventRequest_checkWrapper(:final value)) {
          checked.add(value);
          return operation.responseSerializer.toBytes(
            skir.EmitEventResponse.wrapChecked(
              skir.EventAvailability.available,
            ),
          );
        }
        if (request case skir.EmitEventRequest_emitWrapper(:final value)) {
          if (value.event == wave) sent.add(value);
          return operation.responseSerializer.toBytes(
            skir.EmitEventResponse.notHandled,
          );
        }
        return operation.responseSerializer.toBytes(
          skir.EmitEventResponse.createOpened(
            gateway: "gateway",
            now: clock.now().toUtc(),
          ),
        );
      });
      final host = renderer.host as AuthoredPresentationHost;
      final answers = <ActionAvailability>[];
      final watch = host.capabilities.watchEvent!(wave).listen(answers.add);
      await panel.settle();
      expect(answers.last, const ActionAvailability.available());
      expect(
        checked.single.target,
        skir.EventTarget.wrapSelected(target.session),
      );
      expect(sent, isEmpty);
      final pending = host.capabilities.emitEvent!(wave);
      panel.container.read(chosenPlayerProvider(scope).notifier).choose(null);
      await panel.settle();
      await pending;
      unawaited(watch.cancel());
      expect(sent.single.target, skir.EventTarget.wrapSelected(target.session));
      expect(
        renderer.hostContext.targetProtagonist,
        target.session.protagonist,
      );
      expect(
        renderer.hostContext.session,
        skir.Session(
          protagonist: skir.PrincipalId(kind: "user", id: userId),
          id: skir.SessionId(value: tabSessionId()),
        ),
      );
    },
  );

  testWidgets("the name can be captured once a player is chosen", (
    tester,
  ) async {
    final fixture = titled();
    final (panel, binding) = await open(tester, fixture);

    expect(find.byTooltip("Choose a player first"), findsOneWidget);
    await tester.tap(find.text("Use player name"), warnIfMissed: false);
    await panel.settle();
    expect(titleOf(binding.document, fixture), "Original");

    await chooseSteve(panel);
    await panel.activateWithKeyboard(find.text("Use player name"));
    await panel.settle();
    expect(titleOf(binding.document, fixture), "Steve");
  });

  testWidgets("a capture is refused when the field changed after the click", (
    tester,
  ) async {
    final fixture = titled();
    final (panel, binding) = await open(tester, fixture);
    final seeded = panel.world.requireRealm;
    final saved = seeded.document;
    await chooseSteve(panel);

    await panel.activateWithKeyboard(find.text("Use player name"));
    await panel.settle();
    final saving = binding.save();
    await tester.pump();

    final sent = seeded.saves.single;
    expect(
      sent.edit,
      refusedAfter(
        (remote) => remote.set(
          authoredFieldLocation(fixture.resource, ["title"]),
          skir.DataValue.wrapStringValue("Remote"),
        ),
        saved: saved,
      ),
    );
    sent.confirm();
    await saving;
    expect(titleOf(seeded.document, fixture), "Steve");
  });

  testWidgets("another author's change to the field shows as a conflict and "
      "keeps both values", (tester) async {
    final fixture = titled();
    final (panel, binding) = await open(tester, fixture);
    final seeded = panel.world.requireRealm;
    await chooseSteve(panel);
    await panel.activateWithKeyboard(find.text("Use player name"));
    await panel.settle();

    final remote = AuthoringEdit.fromDocument(seeded.document)
      ..set(
        authoredFieldLocation(fixture.resource, ["title"]),
        skir.DataValue.wrapStringValue("Remote"),
      );
    seeded.serve(remote.toDocument());
    binding.workspace.acceptConfirmed(remote.toDocument());
    await panel.settle();

    final review = await binding.workspace.refreshedConflictReview(
      binding.editingGroup,
    );
    expect(titleOf(binding.document, fixture), "Steve");
    expect(titleOf(seeded.document, fixture), "Remote");
    expect(seeded.saves, isEmpty);
    binding.workspace.resolveConflict(review, AuthoringConflictChoice.useSaved);
    await panel.settle();
    expect(titleOf(binding.document, fixture), "Remote");
  });

  group("a name the server gives", () {
    late AuthoredDraft fixture;
    late PanelDriver panel;
    late RealmEditingBinding binding;
    late FakeRealm realm;
    final said = <String>[];

    /// Opens the title for Ada while Steve is chosen; [answer] is what the
    /// server and the panel engine make of each ask.
    Future<void> openFor(
      WidgetTester tester,
      FutureOr<skir.FieldEditOutcome> Function(skir.EmitEventRequest_Edit edit)
      answer,
    ) async {
      said.clear();
      fixture = titled(action: askName);
      panel = await tester.pumpPanel([
        ...fixture.served,
        playersOnline(const ["Steve"]),
      ]);
      realm = panel.world.requireRealm;
      panel.world.requireEngines.answerEdit = answer;
      binding = await panel.editDraft(fixture, onStatus: said.add);
      await chooseSteve(panel);
    }

    skir.FieldEditOutcome saveSteve(skir.EmitEventRequest_Edit edit) {
      final into = edit.ask.event.destination!;
      return skir.FieldEditOutcome.createCommitted(
        commit: realm.fill(into, skir.DataValue.wrapStringValue("Steve")),
        at: into,
      );
    }

    testWidgets("fills the field and can be taken back", (tester) async {
      await openFor(tester, saveSteve);

      await panel.activateWithKeyboard(find.text("Use player name"));
      await panel.settle();
      expect(titleOf(binding.document, fixture), "Steve");
      expect(find.textContaining("Filled title of "), findsOneWidget);

      await panel.undoLastFill();
      expect(titleOf(binding.document, fixture), "Original");
      expect(realm.undone, hasLength(1));
    });

    testWidgets("comes from the player chosen at the click", (tester) async {
      final asked = <skir.EmitEventRequest_Edit>[];
      final answer = Completer<void>();
      await openFor(tester, (edit) async {
        asked.add(edit);
        await answer.future;
        return saveSteve(edit);
      });
      final scope = realm.scope;
      final steve = panel.container.read(chosenTargetProvider(scope))!.session;

      await panel.activateWithKeyboard(find.text("Use player name"));
      panel.container.read(chosenPlayerProvider(scope).notifier).choose(null);
      await tester.pump();
      answer.complete();
      await panel.settle();

      expect(asked.single.target, skir.EventTarget.wrapSelected(steve));
      expect(titleOf(realm.document, fixture), "Steve");
    });

    testWidgets("that cannot be had leaves the field and tells why", (
      tester,
    ) async {
      await openFor(
        tester,
        (_) => skir.FieldEditOutcome.createUnavailable(
          code: "left",
          message: "The player left",
        ),
      );

      await panel.activateWithKeyboard(find.text("Use player name"));
      await panel.settle();

      expect(said.join(), contains("The player left"));
      expect(titleOf(binding.document, fixture), "Original");
      expect(find.textContaining("Filled"), findsNothing);
    });
  });
}
