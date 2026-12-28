import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  /// Every moment of one time through, a frame apart.
  List<(Duration, StoryMoment)> watched({int? chosen}) => [
    for (var at = Duration.zero; at < storyLasts; at += _frame)
      (at, storyAt(at, chosen: chosen)),
  ];

  test("it tells a conversation, a quest and a cutscene, over and over", () {
    final pieces = [for (final (_, moment) in watched()) moment.page?.piece]
        .nonNulls
        .toSet();
    expect(pieces, StoryPiece.values);
    const later = Duration(seconds: 3);
    expect(storyAt(storyLasts + later), storyAt(later));
    expect(worldAt(storyLasts + later), worldAt(later));
  });

  test("something happens in the world only after it was typed", () {
    for (final (at, moment) in watched()) {
      final page = moment.page;
      final happens = switch (worldAt(at).scene) {
        StoryScene.giving || StoryScene.lighting || StoryScene.night => true,
        _ => false,
      };
      if (page == null || !happens || moment.typing) continue;
      expect(moment.written, page.letters, reason: "at $at");
    }
    final firstLamp = watched().firstWhere((it) => it.$2.lamps == 1).$2;
    expect(firstLamp.page!.piece, StoryPiece.quest);
    expect(firstLamp.typing, isFalse);
  });

  test("a line is typed letter by letter and stays until it is read", () {
    (Duration, StoryMoment)? before;
    for (final (at, moment) in watched()) {
      final last = before?.$2;
      if (last != null && last.page == moment.page) {
        expect(moment.written - last.written, inInclusiveRange(0, 1));
      } else if (last?.page != null) {
        expect(last!.typing, isFalse, reason: "the page went at $at");
      }
      before = (at, moment);
    }
  });

  test("each piece can be seen in full", () {
    for (final piece in StoryPiece.values) {
      final moment = storyAt(inFullView(piece));
      expect(moment.page!.piece, piece);
      expect(moment.written, moment.page!.letters);
      expect(
        moment.asks || moment.lamps == 1 || moment.plays,
        isTrue,
        reason: piece.name,
      );
    }
  });

  test("the answer follows from the choice, which it makes by itself", () {
    List<String> said(int? chosen) => {
      for (final (_, moment) in watched(chosen: chosen))
        if (moment.page case final page?
            when page.piece == StoryPiece.conversation)
          page.text,
    }.toList();
    expect(said(0), hasLength(2));
    expect(said(null), said(0));
    expect(said(1).first, said(0).first);
    expect(said(1).last, isNot(said(0).last));
  });

  group("the clock", () {
    StoryClock clockAt(bool Function(StoryMoment moment) reached) {
      final clock = StoryClock();
      addTearDown(clock.dispose);
      while (!reached(clock.moment.value)) {
        clock.advance(_frame);
      }
      return clock;
    }

    bool asks(StoryMoment moment) => moment.asks;

    test("goes on with the choice of a person at once", () {
      final clock = clockAt(asks)..choose(1);
      expect(clock.moment.value.chosen, 1);
      expect(clock.moment.value.asks, isFalse);
      clock.advance(const Duration(milliseconds: 100));
      expect(clock.moment.value.chosen, 1);
    });

    test("takes no choice when there is none to make", () {
      final clock = StoryClock();
      addTearDown(clock.dispose);
      final before = clock.moment.value;
      clock.choose(1);
      expect(clock.moment.value, before);
    });

    test("forgets the choice once the story starts again", () {
      final clock = clockAt(asks)..choose(1);
      while (clock.moment.value.page != null) {
        clock.advance(_frame);
      }
      while (!clock.moment.value.asks) {
        clock.advance(_frame);
      }
      expect(clock.moment.value.chosen, isNull);
    });

    test("held, it finishes what it does while the world lives on", () {
      final clock = clockAt((moment) => moment.lamps == 1);
      for (var i = 0; i < 2000; i++) {
        clock.advance(_frame, held: true);
      }
      expect(clock.moment.value.lamps, 3);
      expect(clock.world.scene, StoryScene.lighting);
      final before = clock.world.time;
      clock.advance(_frame, held: true);
      expect(clock.world.time - before, _frame);
    });
  });

  group("the world", () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late LottieComposition file;
    setUpAll(() async {
      file = await LottieComposition.fromByteData(
        await rootBundle.load("assets/story_world.json"),
      );
    });

    test("lights each lamp when the story counts it", () {
      final start = file.getMarker("lighting")!.startFrame;
      for (final (index, lit) in lampsLitAfter.indexed) {
        final frame = file.getMarker("lit ${index + 1}")!.startFrame - start;
        expect(
          lit.inMilliseconds,
          closeTo(frame / file.frameRate * 1000, 1000 / file.frameRate),
        );
      }
    });

    test("finishes each scene before the next one", () {
      final longest = <StoryScene, Duration>{};
      for (final (at, _) in watched()) {
        final (:scene, :time) = worldAt(at);
        longest[scene] = time;
      }
      for (final MapEntry(key: scene, value: time) in longest.entries) {
        final once = file.getMarker(scene.name)?.durationFrames ?? 0;
        expect(
          time.inMilliseconds + 17,
          greaterThanOrEqualTo(once / file.frameRate * 1000),
          reason: scene.name,
        );
        expect(file.getMarker("${scene.name} on"), isNotNull);
      }
      expect(longest.keys, StoryScene.values);
    });
  });
}
