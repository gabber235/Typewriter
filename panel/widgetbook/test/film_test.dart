import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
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

  Future<void> until(
    WidgetTester tester,
    bool Function() there, {
    int frames = 1,
  }) async {
    for (var turn = 0; turn < 1000 && !there(); turn++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(microseconds: 16667) * frames);
    }
    expect(there(), isTrue, reason: "the film never got there");
  }

  testWidgets("a film opens, jumps, plays forward, pauses and steps", (
    tester,
  ) async {
    await tester.pumpStory(theBigOneUseCase, window: const Size(1100, 760));
    final reel = tester.widget<FilmBar>(find.byType(FilmBar)).reel;
    await until(tester, () => !reel.seeks && reel.frame > 0);
    expect(reel.plays, isTrue);

    reel.goTo(90);
    await until(tester, () => !reel.seeks && reel.frame >= 90, frames: 4);
    final at = reel.frame;
    await until(tester, () => reel.frame > at + 10, frames: 4);
    expect(reel.plays, isTrue);

    await tester.tap(find.bySemanticsLabel("Pause"));
    await until(tester, () => !reel.runs);
    final paused = reel.frame;
    expect(reel.plays, isFalse);

    reel.step(1);
    await until(tester, () => !reel.seeks && !reel.runs);
    expect(reel.frame, paused + 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
