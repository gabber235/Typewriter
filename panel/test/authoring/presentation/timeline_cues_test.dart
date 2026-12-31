import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final intro = cue("Intro", from: 10, to: 20);
  final outro = cue("Outro", from: 40, to: 50);
  final music = cue("Music", from: 0, to: 30);
  final opening = scene(
    "Opening",
    tracks: [
      track("Camera", cues: [intro, outro]),
      track("Sound", cues: [music]),
    ],
  );

  testWidgets("arrows alone reach a cue from the scene's surface", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(scenes: [opening]),
    ]);
    await panel.openSurface(opening.sceneId);

    // Switch Focus moves by direction: down into the surface, past the way
    // around above it and the buttons that size the tracks to the Camera track;
    // right past the
    // timeline's header width handle, which lets arrows pass while it is
    // not resizing, onto the Sound track's cue; then up to the Camera track's
    // first cue.
    for (var step = 0; step < 4; step++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
    for (var step = 0; step < 2; step++) {
      await panel.press(LogicalKeyboardKey.arrowRight);
    }
    await panel.press(LogicalKeyboardKey.arrowUp);

    expect(panel.focused, "Intro");
  });

  testWidgets("a track carried over a scene has its row and its frames there "
      "before it lands", (tester) async {
    final camera = track("Camera", cues: [intro]);
    final sound = track("Sound", cues: [music]);
    final ending = scene("Ending", tracks: [sound, camera]);
    // The definitions here only link a track that belongs nowhere.
    final both = realmDocument(scenes: [ending]);
    final link = both.links.singleWhere(
      (link) => link.first == ending.sceneId && link.second == camera.trackId,
    );
    final panel = await tester.pumpPanel(
      adaServing(
        both.changedRemotely(
          (edit) => edit.disconnect(
            skir.LinkOccurrence(
              id: skir.LinkOccurrenceId(
                endpoint: both.catalog.snapshot.relations
                    .singleWhere((item) => item.id == link.contract)
                    .first
                    .id,
                location: skir.ValueLocation(
                  resource: ending.sceneId,
                  path: link.firstLocation!,
                ),
              ),
              source: ending.sceneId,
              target: skir.LinkTarget(
                resource: camera.trackId,
                opposite: link.secondLocation,
                inlet: null,
              ),
            ),
          ),
        ),
      ),
    );
    await panel.openSurface(ending.sceneId);
    final source = await panel.showDraggable(camera.trackId, "Drag track");

    final drag = await tester.startGesture(source.center);
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(find.text("Intro"), findsNothing);
    await drag.moveTo(tester.getCenter(find.byType(Timeline)));
    await tester.pumpAndSettle();
    final shown = tester.getRect(find.text("Intro"));
    expect(panel.working.relations.ownedBy(ending.sceneId), [sound.trackId]);

    await drag.up();
    await panel.settle();
    expect(panel.working.relations.ownedBy(ending.sceneId), [
      sound.trackId,
      camera.trackId,
    ]);
    // It grew a little, as what lands is selected.
    expect(
      tester.getCenter(find.text("Intro")),
      offsetMoreOrLessEquals(shown.center, epsilon: 1),
    );
  });

  testWidgets("a scene without tracks says how it begins", (tester) async {
    final empty = scene("Empty");
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(scenes: [empty]),
    ]);
    await panel.openSurface(empty.sceneId);

    expect(panel.shows("Nothing here yet"), isTrue);
  });

  testWidgets("a cue moved with Shift M and arrows saves its new frames "
      "when Escape commits", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(scenes: [opening]),
    ]);
    await panel.openSurface(opening.sceneId);
    await panel.tabTo("Intro", limit: 40);
    await panel.press(LogicalKeyboardKey.space);
    expect(panel.resources.selected, [intro.cueId]);

    await panel.pressShifted(LogicalKeyboardKey.keyM);
    for (var step = 0; step < 3; step++) {
      await panel.press(LogicalKeyboardKey.arrowRight);
    }
    expect(
      panel.world.requireRealm.saves,
      isEmpty,
      reason: "the move is a preview until Escape commits it",
    );
    await panel.press(LogicalKeyboardKey.escape);

    await panel.eventually(() {
      final saved = panel.world.requireRealm.document;
      expect(saved.frames(intro.cueId), (13, 23));
      expect(saved.frames(outro.cueId), (40, 50));
      expect(saved.frames(music.cueId), (0, 30));
    });
    // The inspector reads the saved cue again.
    await panel.settle();
  });

  group("a cue that can hold cues", () {
    final breath = cue("Breath", from: 5, to: 15);
    final climbs = cue("Climbs", from: 20, to: 80, cues: [breath]);
    final trips = cue("Trips", from: 90, to: 110);
    final stairs = scene(
      "Stairs",
      tracks: [
        track("Keeper", cues: [climbs, trips]),
      ],
    );
    final keeper = stairs.tracks.single;

    Future<PanelDriver> open(WidgetTester tester) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(scenes: [stairs]),
      ]);
      await panel.openSurface(stairs.sceneId);
      return panel;
    }

    for (final (name, dragged, by, owner, frames) in [
      (
        "takes in what is dragged onto it",
        trips,
        (WidgetTester tester, PanelDriver panel) =>
            panel.item("Breath").rect.center - panel.item("Trips").rect.center,
        climbs.cueId,
        null,
      ),
      (
        "lets go of what is dragged off it",
        breath,
        (WidgetTester tester, PanelDriver panel) => Offset(
          panel.item("Trips").rect.right - panel.item("Breath").rect.left + 40,
          30,
        ),
        keeper.trackId,
        null,
      ),
      (
        "takes along what it holds",
        climbs,
        (WidgetTester tester, PanelDriver panel) => const Offset(60, 0),
        keeper.trackId,
        (5, 15),
      ),
    ]) {
      testWidgets(name, (tester) async {
        final panel = await open(tester);
        final way = by(tester, panel);
        final pointer = await tester.startGesture(
          panel.item(dragged.name).rect.topCenter + const Offset(0, 20),
          kind: PointerDeviceKind.mouse,
        );
        for (var step = 0; step < 10; step++) {
          await pointer.moveBy(way / 10);
          await tester.pump(const Duration(milliseconds: 50));
        }
        await pointer.up();
        await panel.settle();

        final realm = panel.world.requireRealm;
        expect(realm.saves, hasLength(1));
        expect(realm.document.relations.ownerOf(dragged.cueId), owner);
        if (frames != null) {
          expect(realm.document.frames(breath.cueId), frames);
          expect(realm.document.relations.ownerOf(breath.cueId), climbs.cueId);
        }
      });
    }

    testWidgets("the arrows take a cue out of another and back in", (
      tester,
    ) async {
      final panel = await open(tester);
      await panel.tabTo("Breath", limit: 40);
      await panel.press(LogicalKeyboardKey.space);
      await panel.pressShifted(LogicalKeyboardKey.keyM);
      await panel.press(LogicalKeyboardKey.arrowUp);
      await panel.press(LogicalKeyboardKey.escape);
      await panel.settle();

      final realm = panel.world.requireRealm;
      expect(realm.document.relations.ownerOf(breath.cueId), keeper.trackId);
      expect(realm.document.frames(breath.cueId), (25, 35));

      await panel.pressShifted(LogicalKeyboardKey.keyM);
      await panel.press(LogicalKeyboardKey.arrowDown);
      await panel.press(LogicalKeyboardKey.escape);
      await panel.settle();
      expect(realm.document.relations.ownerOf(breath.cueId), climbs.cueId);
      expect(realm.document.frames(breath.cueId), (5, 15));
    });
  });

  testWidgets("a tall cue tells its words, or is drawn as its type tells", (
    tester,
  ) async {
    const words = "It was lit an hour ago, and nobody has been here since.";
    final night = scene(
      "Night",
      tracks: [
        track(
          "Narrator",
          cues: [
            cue("Lit", kind: "wordsCue", from: 0, to: 60, says: words),
            cue("Glow", kind: "lightCue", from: 70, to: 130),
          ],
        ),
      ],
    );
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(
        scenes: [night],
        catalog: libraryCatalog(drawnKinds: {"lightCue"}),
      ),
    ]);
    await panel.openSurface(night.sceneId);
    final drawn = find.descendant(
      of: find.byType(TimelineCue),
      matching: find.byType(PortablePresentationNodeRenderer),
    );
    expect(find.text(words), findsNothing);
    expect(drawn, findsNothing);

    await panel.tabTo("Lit", limit: 40);
    for (var step = 0; step < 5; step++) {
      await panel.press(LogicalKeyboardKey.keyA);
    }
    await panel.settle();
    expect(find.text(words), findsOneWidget);
    expect(drawn, findsOneWidget);
    expect(panel.world.requireRealm.saves, isEmpty);
  });

  Future<PanelDriver> openScene(WidgetTester tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(scenes: [opening]),
    ]);
    await panel.openSurface(opening.sceneId);
    return panel;
  }

  Rect cueAt(WidgetTester tester, String name) =>
      tester.getRect(find.text(name).first);

  Future<void> dragMouse(
    WidgetTester tester,
    Offset from,
    Offset to, {
    int buttons = kPrimaryButton,
  }) async {
    final hand = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    for (var step = 1; step <= 6; step++) {
      await hand.moveTo(Offset.lerp(from, to, step / 6)!);
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
  }

  testWidgets("dragging the ground with the mouse selects the cues that the "
      "box touches", (tester) async {
    final panel = await openScene(tester);
    // Between both cues of the first track, down to the cue of the second.
    final between = Offset(
      cueAt(tester, "Outro").left - 40,
      cueAt(tester, "Intro").center.dy,
    );

    await dragMouse(tester, between, cueAt(tester, "Music").center);

    expect(panel.resources.selected, contains(music.cueId));
    expect(panel.resources.selected, isNot(contains(outro.cueId)));
    expect(panel.world.requireRealm.saves, isEmpty);
  });

  testWidgets("dragging with the right button moves the timeline, also from a "
      "cue", (tester) async {
    final panel = await openScene(tester);
    for (var step = 0; step < 4; step++) {
      await panel.press(LogicalKeyboardKey.equal);
    }
    final before = cueAt(tester, "Outro");

    await dragMouse(
      tester,
      before.center,
      before.center - const Offset(60, 0),
      buttons: kSecondaryButton,
    );

    expect(cueAt(tester, "Outro").left, closeTo(before.left - 60, 1));
    expect(panel.resources.selected, isEmpty);
    expect(panel.world.requireRealm.saves, isEmpty);
  });

  for (final (kind, name, kept) in const [
    ("track", "Camera", "Sound"),
    ("block", "Intro", "Outro"),
  ]) {
    testWidgets("a right click on a $kind opens the menu that deletes it", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(scenes: [opening]),
        operations(const [RealmOperation.delete()]),
      ]);
      await panel.openSurface(opening.sceneId);

      final menu = await panel.item(name).contextMenu();
      expect(menu.entries, contains("Delete"));
      await tester.holdAt(
        menu.rectOf("Delete").center,
        weight: HoldWeight.light,
      );
      await panel.settle();

      expect(panel.shows(name), isFalse);
      expect(panel.shows(kept), isTrue);
    });
  }

  testWidgets("a scene is lit while the playhead is on it, and not after", (
    tester,
  ) async {
    final playhead = ValueNotifier<TimelinePlayhead?>(null);
    addTearDown(playhead.dispose);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(scenes: [opening]),
      playersOnline(const ["Steve"]),
      remembersPlayer("Steve"),
      _SceneXRay(opening.sceneId, playhead),
    ]);
    await panel.openSurface(opening.sceneId);
    expect(find.byType(TimelinePlayheadLight), findsNothing);

    playhead.value = TimelinePlayhead(
      player: "Steve",
      frame: 15,
      since: DateTime(2026),
    );
    await tester.pump();
    expect(find.bySemanticsLabel("Plays for Steve now"), findsOneWidget);

    playhead.value = TimelinePlayhead(
      player: "Steve",
      frame: 25,
      since: DateTime(2026),
      plays: false,
    );
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp("Waits for Steve at frame")),
      findsOneWidget,
    );

    playhead.value = null;
    await tester.pump();
    expect(find.byType(TimelinePlayheadLight), findsNothing);
  });
}

final class _SceneXRay extends Trait {
  const _SceneXRay(this.sceneId, this.playhead);

  final skir.ResourceId sceneId;
  final ValueNotifier<TimelinePlayhead?> playhead;

  @override
  Slot get slot => const Slot("scene xray playhead");

  @override
  String get description => "scene playhead";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    playerXRayProvider.overrideWith((ref, _) {
      void notify() => ref.invalidateSelf();
      playhead.addListener(notify);
      ref.onDispose(() => playhead.removeListener(notify));
      final current = playhead.value;
      return current == null
          ? const PlayerXRay()
          : PlayerXRay(scenes: {sceneId: current});
    }),
  );
}
