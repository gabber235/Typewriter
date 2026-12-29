import "package:flutter_test/flutter_test.dart";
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
    // around above it to the Camera track; right past the
    // timeline's header width handle, which lets arrows pass while it is
    // not resizing, onto the Sound track's cue; then up to the Camera track's
    // first cue.
    for (var step = 0; step < 3; step++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
    for (var step = 0; step < 2; step++) {
      await panel.press(LogicalKeyboardKey.arrowRight);
    }
    await panel.press(LogicalKeyboardKey.arrowUp);

    expect(panel.focused, "Intro");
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
}
