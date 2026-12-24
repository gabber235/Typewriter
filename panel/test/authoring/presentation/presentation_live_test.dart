import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final other = skir.ResourceId(value: "message:two");
  final mood = testTypeId("Mood");
  final waved = testTypeId("Waved");
  final target = skir.ExpressionBindingId(value: "context:host.target");
  final value = skir.ExpressionBindingId(value: "live.value");
  final reason = skir.ExpressionBindingId(value: "live.reason");
  final item = skir.ExpressionBindingId(value: "live.item");
  final picked = skir.ExpressionBindingId(value: "picked");
  final steve = skir.PrincipalId(kind: "minecraft", id: "steve");
  final alex = skir.PrincipalId(kind: "minecraft", id: "alex");

  skir.TypeTemplate named(skir.TypeDefinitionId type) =>
      skir.TypeTemplate.createNamed(definition: type, arguments: const []);

  skir.ExpressionNode read(skir.ExpressionBindingId binding, [String? field]) =>
      skir.ExpressionNode.createInput(
        binding: binding,
        path: field == null ? editorRootPath : editorRootPath.field(field),
      );

  skir.PresentationNode text(String id, skir.ExpressionNode value) =>
      presentationNode(id, textElement(value));

  Map<String, skir.DataValue> moodOf(skir.PrincipalId player, String word) => {
    "player": player.toProtagonistValue(),
    "word": skir.DataValue.wrapStringValue(word),
  };

  /// The mood of the chosen player.
  skir.PresentationNode one() => presentationNode(
    "one",
    skir.PresentationElement.createLive(
      type: mood,
      keys: [skir.LiveKeyExpression(name: "player", value: read(target))],
      cardinality: skir.LiveCardinality.one,
      valueBinding: skir.BindingDeclaration(id: value, type: named(mood)),
      present: text("one.present", read(value, "word")),
      absent: text("one.absent", textLiteral("No mood")),
      loading: text("one.loading", textLiteral("Reading the mood")),
      reasonBinding: skir.BindingDeclaration(
        id: reason,
        type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
      ),
      unavailable: text("one.unavailable", read(reason)),
    ),
  );

  /// The mood of everyone.
  skir.PresentationNode all() => presentationNode(
    "all",
    skir.PresentationElement.createLive(
      type: mood,
      keys: const [],
      cardinality: skir.LiveCardinality.all,
      valueBinding: skir.BindingDeclaration(
        id: value,
        type: skir.TypeTemplate.createNamed(
          definition: testTypeId("List", namespace: "typewriter"),
          arguments: [named(mood)],
        ),
      ),
      present: presentationNode(
        "all.present",
        skir.PresentationElement.createRepeated(
          source: read(value),
          itemBinding: skir.BindingDeclaration(id: item, type: named(mood)),
          presentation: skir.SequencePresentation(
            item: text("all.item", read(item, "word")),
            empty: null,
            separator: null,
            layout: skir.SequenceLayout.wrapChildren(
              skir.ChildrenLayout.wrapColumn(
                skir.AxisChildrenLayout.defaultInstance,
              ),
            ),
          ),
        ),
      ),
      absent: text("all.absent", textLiteral("Nobody has a mood")),
      loading: null,
      reasonBinding: skir.BindingDeclaration(
        id: reason,
        type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
      ),
      unavailable: null,
    ),
  );

  /// Opens the resource the followed player picks, and says when they wave.
  skir.PresentationNode picks() => presentationNode(
    "picks",
    skir.PresentationElement.createPicks(
      handlers: [
        skir.PickHandler(
          event: PlayerFollow.picked,
          eventBinding: skir.BindingDeclaration(
            id: picked,
            type: named(PlayerFollow.picked),
          ),
          reaction: skir.PickReaction.createNavigate(
            resource: read(picked, "resource"),
            mode: skir.ResourceNavigationMode.open,
          ),
        ),
        skir.PickHandler(
          event: waved,
          eventBinding: skir.BindingDeclaration(id: picked, type: named(waved)),
          reaction: skir.PickReaction.wrapNotify(read(picked, "words")),
        ),
      ],
    ),
  );

  AuthoredDraft draft(skir.PresentationNode layout) => AuthoredDraft.titled(
    inspectorLayout: layout,
    contextInputs: [
      skir.PresentationContextInput(
        binding: skir.BindingDeclaration(
          id: target,
          type: named(EnginePrincipalValue.protagonistType.definition),
        ),
        source: skir.PresentationContextSource.wrapHost(
          skir.HostContextInput.targetProtagonist,
        ),
      ),
    ],
    types: [
      ...compiledSdkControlCatalog.types,
      declaredRecord(
        mood,
        fields: {
          "player": named(EnginePrincipalValue.protagonistType.definition),
          "word": skir.ScalarKind.text,
        },
      ),
      declaredRecord(waved, fields: {"words": skir.ScalarKind.text}),
      declaredRecord(
        PlayerFollow.picked,
        fields: {"resource": skir.ScalarKind.text},
      ),
    ],
  );

  Future<PanelDriver> open(
    WidgetTester tester,
    skir.PresentationNode layout, {
    List<String>? said,
  }) async {
    final fixture = draft(layout);
    fixture.draft.create(other, fixture.draft.resources[fixture.resource]!);
    final panel = await tester.pumpPanel([
      ...fixture.servedHeld,
      playersOnline(const ["Steve", "Alex"]),
    ]);
    await panel.editDraft(fixture, onStatus: said?.add);
    return panel;
  }

  Future<void> choose(PanelDriver panel, String? name) async {
    final scope = panel.world.requireRealm.scope;
    final players = await panel.loaded(onlinePlayersProvider(scope));
    panel.container
        .read(chosenPlayerProvider(scope).notifier)
        .choose(
          players.requireValue.firstWhereOrNull(
            (player) => player.name == name,
          ),
        );
    await panel.settle();
  }

  void close(PanelDriver panel) =>
      panel.container.read(appRouterProvider).navigatorKey.currentState!.pop();

  int moodsWatched(PanelDriver panel, [skir.PrincipalId? player]) =>
      panel.world.requireEngines.watchersOf(
        mood,
        bound: {if (player != null) "player": player.toProtagonistValue()},
      );

  group("a watch", () {
    testWidgets("reads nothing and says why until a player is chosen", (
      tester,
    ) async {
      final panel = await open(tester, one());

      expect(find.text("Choose a player first"), findsOneWidget);
      expect(moodsWatched(panel), 0);
    });

    testWidgets("shows loading, then the value, that it has none, and why it "
        "is not known", (tester) async {
      final panel = await open(tester, one());
      final engines = panel.world.requireEngines;
      await choose(panel, "Steve");
      expect(find.text("Reading the mood"), findsOneWidget);

      engines.hold(mood, [moodOf(steve, "calm"), moodOf(alex, "angry")]);
      await panel.settle();
      expect(find.text("calm"), findsOneWidget);
      expect(find.text("angry"), findsNothing);

      engines.hold(mood, [moodOf(alex, "angry")]);
      await panel.settle();
      expect(find.text("No mood"), findsOneWidget);

      engines.failToRead(mood, "The survival server is away");
      await panel.settle();
      expect(find.text("The survival server is away"), findsOneWidget);
    });

    testWidgets("never shows the value of the player chosen before", (
      tester,
    ) async {
      final panel = await open(tester, one());
      final engines = panel.world.requireEngines
        ..hold(mood, [moodOf(steve, "calm")]);
      await choose(panel, "Steve");
      expect(find.text("calm"), findsOneWidget);

      await choose(panel, "Alex");
      expect(find.text("No mood"), findsOneWidget);
      expect(find.text("calm"), findsNothing);
      expect(moodsWatched(panel, steve), 0);
      expect(moodsWatched(panel, alex), 1);

      engines.hold(mood, [moodOf(steve, "calm"), moodOf(alex, "angry")]);
      await panel.settle();
      expect(find.text("angry"), findsOneWidget);
    });

    testWidgets("shows the newest value while two servers have one", (
      tester,
    ) async {
      final panel = await open(tester, one());
      panel.world.requireEngines.hold(mood, [
        moodOf(steve, "before the move"),
        moodOf(steve, "after the move"),
      ]);
      await choose(panel, "Steve");

      expect(find.text("after the move"), findsOneWidget);
    });

    testWidgets("of all shows everyone without a chosen player", (
      tester,
    ) async {
      final panel = await open(tester, all());
      final engines = panel.world.requireEngines
        ..hold(mood, [moodOf(steve, "calm"), moodOf(alex, "angry")]);
      await panel.settle();
      expect(find.text("calm"), findsOneWidget);
      expect(find.text("angry"), findsOneWidget);

      engines.hold(mood, const []);
      await panel.settle();
      expect(find.text("Nobody has a mood"), findsOneWidget);
    });

    testWidgets("ends when its pane closes", (tester) async {
      final panel = await open(tester, one());
      await choose(panel, "Steve");
      expect(moodsWatched(panel, steve), 1);

      close(panel);
      await panel.settle();

      expect(moodsWatched(panel, steve), 0);
    });

    testWidgets("says so when a value does not fit its type", (tester) async {
      final panel = await open(tester, one());
      panel.world.requireEngines.hold(mood, [
        {...moodOf(steve, "calm"), "word": skir.DataValue.wrapBoolean(true)},
      ]);
      await choose(panel, "Steve");

      expect(
        find.text("The server sent a value this panel cannot read"),
        findsOneWidget,
      );
    });

    testWidgets("says so when the user may not read it", (tester) async {
      final fixture = draft(all());
      final panel = await tester.pumpPanel([
        ...fixture.servedHeld,
        enginesRefuse,
      ]);
      await panel.editDraft(fixture);

      expect(
        find.descendant(
          of: find.byType(AuthoredResourceEditor),
          matching: find.text("You may not see this"),
        ),
        findsOneWidget,
      );
      expect(moodsWatched(panel), 0);
    });
  });

  group("picks", () {
    final followSteve = find.text("Follow what Steve selects");
    final following = find.text("Following what Steve selects. Select to stop");

    void wave(PanelDriver panel, String player, String words) => panel
        .world
        .requireEngines
        .raise(player, waved, {"words": skir.DataValue.wrapStringValue(words)});

    /// Steve is followed from the pane, with the keyboard alone.
    Future<PanelDriver> follow(
      WidgetTester tester, {
      List<String>? said,
    }) async {
      final panel = await open(tester, picks(), said: said);
      await choose(panel, "Steve");
      await panel.activateWithKeyboard(followSteve);
      await panel.settle();
      return panel;
    }

    testWidgets("need a chosen player who accepts", (tester) async {
      final said = <String>[];
      final panel = await open(tester, picks(), said: said);
      expect(
        find.text("Choose a player to follow what they select"),
        findsOneWidget,
      );
      expect(panel.world.requireEngines.invited, isEmpty);

      await choose(panel, "Steve");
      wave(panel, "Steve", "before the follow");
      await panel.activateWithKeyboard(followSteve);
      wave(panel, "Steve", "before the answer");
      await panel.settle();
      expect(said, isEmpty);

      panel.world.requireEngines.accept("Steve");
      await panel.settle();
      expect(following, findsOneWidget);
      wave(panel, "Steve", "hello");
      wave(panel, "Alex", "not me");
      await panel.settle();
      expect(said, ["hello"]);
    });

    testWidgets("open the picked resource", (tester) async {
      final panel = await follow(tester);
      panel.world.requireEngines
        ..accept("Steve")
        ..pick("Steve", other);

      await panel.eventually(
        () => expect(Uri.decodeComponent(panel.path), endsWith(other.value)),
      );
      await panel.settle();
    });

    testWidgets("that are equal each count once", (tester) async {
      final said = <String>[];
      final panel = await follow(tester, said: said);
      panel.world.requireEngines.accept("Steve");
      await panel.settle();

      wave(panel, "Steve", "hello");
      wave(panel, "Steve", "hello");
      await panel.settle();
      await tester.pump(const Duration(seconds: 1));

      expect(said, ["hello", "hello"]);
    });

    testWidgets("reach no pane that closed, nor one that opens later", (
      tester,
    ) async {
      final said = <String>[];
      final panel = await follow(tester, said: said);
      final engines = panel.world.requireEngines..accept("Steve");
      await panel.settle();
      final open = engines.openViews;

      wave(panel, "Steve", "first");
      await panel.settle();
      close(panel);
      await panel.settle();
      expect(engines.openViews, open - 1);
      wave(panel, "Steve", "nobody hears this");
      await panel.editDraft(draft(picks()), onStatus: said.add);

      expect(said, ["first"]);
    });

    testWidgets("reach only the pane that followed last", (tester) async {
      final said = <String>[];
      final panel = await follow(tester, said: said);
      panel.world.requireEngines.accept("Steve");
      await panel.settle();

      final second = <String>[];
      await panel.editDraft(draft(picks()), onStatus: second.add);
      await panel.activateWithKeyboard(followSteve);
      await panel.settle();
      wave(panel, "Steve", "for the other pane");
      await panel.settle();

      expect(second, ["for the other pane"]);
      expect(said, isEmpty);
      expect(panel.world.requireEngines.invited, hasLength(1));
      await panel.closeAbove();
      expect(followSteve, findsOneWidget);
    });

    testWidgets("stop when another player is chosen", (tester) async {
      final said = <String>[];
      final panel = await follow(tester, said: said);
      panel.world.requireEngines.accept("Steve");
      await panel.settle();

      await choose(panel, "Alex");
      wave(panel, "Steve", "too late");
      await panel.settle();

      expect(find.text("Follow what Alex selects"), findsOneWidget);
      expect(said, isEmpty);
    });
  });
}
