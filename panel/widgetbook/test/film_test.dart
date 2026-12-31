import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/auth/presentation/route.stories.dart";
import "package:widgetbook_workspace/support/film/film.dart";
import "package:widgetbook_workspace/support/film/film_bar.dart";
import "package:widgetbook_workspace/support/film/film_time.dart";

import "support/stories.dart";

class _FilmTestBinding extends AutomatedTestWidgetsFlutterBinding
    with FilmTime {}

void main() {
  _FilmTestBinding();
  setUpAll(loadStoryFonts);

  /// Lets the film go on until it is [there], as a screen would that shows one
  /// of every [frames] frames.
  Future<void> until(
    WidgetTester tester,
    bool Function() there, {
    int frames = 1,
  }) async {
    for (var turn = 0; turn < 4000 && !there(); turn++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(microseconds: 16667) * frames);
    }
    expect(there(), isTrue, reason: "the film never got there");
  }

  Future<FilmReel> open(WidgetTester tester, WidgetBuilder story) async {
    await tester.pumpStory(story, window: const Size(1100, 760));
    final reel = tester.widget<FilmBar>(find.byType(FilmBar)).reel;
    await until(tester, () => !reel.seeks && reel.frame > 0);
    return reel;
  }

  Future<void> goTo(WidgetTester tester, FilmReel reel, int frame) async {
    reel
      ..pause()
      ..goTo(frame);
    await until(tester, () => !reel.seeks && !reel.runs);
    expect(reel.frame, frame);
  }

  /// Plays to [frame], or a few further. The reel makes every frame on the way,
  /// but paints only what the screen shows, and painting costs the most.
  Future<void> playTo(WidgetTester tester, FilmReel reel, int frame) async {
    reel.play();
    await until(tester, () => reel.frame >= frame, frames: 4);
    reel.pause();
    await until(tester, () => !reel.runs);
  }

  /// What the panel shows, pixel by pixel.
  Future<Uint8List> picture(WidgetTester tester) async {
    await tester.pump();
    final panel = tester.allRenderObjects.whereType<FilmPicture>().single;
    return (await tester.runAsync(() async {
      final image = await panel.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    }))!;
  }

  /// Which part of two pictures is not the same.
  double difference(Uint8List one, Uint8List other) {
    expect(one.length, other.length);
    var count = 0;
    for (var i = 0; i < one.length; i += 4) {
      if (one[i] != other[i] ||
          one[i + 1] != other[i + 1] ||
          one[i + 2] != other[i + 2]) {
        count++;
      }
    }
    return count * 4 / one.length;
  }

  for (final (name, story, answer) in [
    ("The big one", theBigOneUseCase, const TheBigOne().question.answers[1]),
    (
      "The littlest gatekeeper",
      littlestGatekeeperUseCase,
      const LittlestGatekeeper().question.answers[1],
    ),
  ]) {
    testWidgets("going back in $name shows what playing showed", (
      tester,
    ) async {
      final reel = await open(tester, story);
      final asks = reel.marks
          .firstWhere((mark) => mark.name == "The answers")
          .frame;
      final played = <int, Uint8List>{};
      Future<void> play(int frames) async {
        await playTo(tester, reel, reel.frame + frames);
        played[reel.frame] = await picture(tester);
      }

      await goTo(tester, reel, 40);
      await play(60);
      await play(150);
      await goTo(tester, reel, asks - 20);
      await play(40);

      // Somebody gives another answer than the story does by itself.
      final whole = reel.length;
      reel.play();
      await until(tester, () => reel.runs);
      await tester.tap(find.byKey(ValueKey(answer)));
      await play(8);
      expect(reel.length, lessThan(whole));
      await play(130);
      await play(200);

      for (final frame in played.keys.toList().reversed) {
        await goTo(tester, reel, frame);
        expect(
          difference(played[frame]!, await picture(tester)),
          0,
          reason: "frame $frame",
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  for (final (name, story) in [
    ("The littlest gatekeeper", littlestGatekeeperUseCase),
    ("The big one", theBigOneUseCase),
    ("Ankle deep", ankleDeepUseCase),
    ("One more block", oneMoreBlockUseCase),
  ]) {
    testWidgets("a jump in $name shows what playing up to there shows", (
      tester,
    ) async {
      final reel = await open(tester, story);
      final played = <int, Uint8List>{};
      await goTo(tester, reel, 0);
      const shares = [0.0, 0.28, 0.61, 0.9];
      for (final share in Cases.now.of(shares, short: 2)) {
        final from = (reel.length * share).round();
        if (from > reel.frame) await goTo(tester, reel, from);
        for (final frames in const [12, 40]) {
          await playTo(tester, reel, reel.frame + frames);
          played[reel.frame] = await picture(tester);
        }
      }
      for (final MapEntry(key: frame, value: shown)
          in played.entries.toList().reversed) {
        await goTo(tester, reel, frame);
        expect(
          difference(shown, await picture(tester)),
          0,
          reason: "frame $frame",
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  testWidgets("a click shows its frame and plays on from there", (
    tester,
  ) async {
    final reel = await open(tester, ankleDeepUseCase);
    reel
      ..goTo(3000)
      ..goTo(1200)
      ..goTo(2400);
    await until(tester, () => reel.frame >= 2400);
    expect(reel.frame, lessThan(2410), reason: "it went there at once");
    await until(tester, () => reel.frame > 2430);
    expect(reel.plays, isTrue);

    // While somebody holds the line it shows what is under the pointer.
    reel
      ..held = true
      ..goTo(600);
    await until(tester, () => !reel.seeks && !reel.runs);
    expect(reel.frame, 600);
    reel.held = false;
    await until(tester, () => reel.frame > 620);

    reel
      ..step(1)
      ..step(1)
      ..step(-10);
    final asked = reel.frame;
    await until(tester, () => !reel.seeks && !reel.runs);
    expect(reel.plays, isFalse);
    expect(reel.frame, inInclusiveRange(asked - 8, asked - 4));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("the bar goes to any frame and says which one shows", (
    tester,
  ) async {
    final reel = await open(tester, theBigOneUseCase);
    Future<void> shows(int frame, String time) async {
      await until(tester, () => !reel.seeks && !reel.runs);
      expect(reel.frame, frame);
      expect(
        find.textContaining("$time  frame $frame of ${reel.length}"),
        findsOne,
      );
    }

    await tester.tap(find.bySemanticsLabel("Pause"));
    await goTo(tester, reel, 90);
    await shows(90, "0:01.500");
    await tester.tap(
      find.bySemanticsLabel("One frame forward, ten with Shift"),
    );
    await shows(91, "0:01.516");
    await tester.tap(find.bySemanticsLabel("One frame back, ten with Shift"));
    await shows(90, "0:01.500");

    // It stays there, however long somebody looks.
    final before = await picture(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(difference(before, await picture(tester)), 0);

    // A press close to a mark goes exactly there.
    final line = tester.getRect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == "Moment of the story",
      ),
    );
    final mark = reel.marks[2];
    await tester.tapAt(
      Offset(
        line.left + 10 + (line.width - 16) * mark.frame / reel.length,
        line.center.dy,
      ),
    );
    await until(tester, () => !reel.seeks);
    expect(reel.frame, mark.frame);
    expect(reel.beat, mark.name);

    // The line has the keys now.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await until(tester, () => !reel.seeks);
    expect(reel.frame, mark.frame + 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await until(tester, () => !reel.seeks);
    expect(reel.frame, mark.frame - 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await until(tester, () => !reel.seeks);
    expect(reel.frame, mark.frame + 9);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await until(tester, () => !reel.seeks);
    expect(reel.frame, mark.frame);

    // Whoever holds the button goes on.
    final hold = await tester.startGesture(
      tester.getCenter(
        find.bySemanticsLabel("One frame forward, ten with Shift"),
      ),
    );
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(microseconds: 16667));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await hold.up();
    await until(tester, () => !reel.seeks);
    expect(reel.frame, greaterThan(mark.frame + 5));

    await tester.tap(find.text("Tenth"));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    final from = reel.frame;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    expect(reel.frame - from, inInclusiveRange(5, 7));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
