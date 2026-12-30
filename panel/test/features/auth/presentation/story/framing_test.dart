import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/story.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final window in const [
    Size(1400, 900),
    Size(1920, 1080),
    Size(1280, 720),
    Size(2560, 1080),
    Size(1024, 1366),
    Size(844, 390),
    Size(390, 844),
    Size(360, 640),
  ]) {
    testWidgets("nobody who matters is cut off at $window", (tester) async {
      final StoryWorld(:stage, :inside, :sceneOf) = await _worldOn(
        tester,
        window,
      );
      final faults = <String, String>{};
      for (final tale in storyTales) {
        final scene = sceneOf(tale);
        for (var chosen = 0; chosen < 2; chosen++) {
          for (var at = 1.0; at < tale.ends; at += 1 / 10) {
            final take = Take(at: at, life: at, chosen: chosen);
            final frame = scene.framing.at(take, stage: stage, inside: inside);
            scene.play(take);
            final lens = Lens(
              scene.shot,
              size: stage.size * frame.closer,
              middle: stage.center + frame.by,
            );
            for (final thing in scene.whoMatters(take)) {
              if (!thing.shown) continue;
              var out = 0.0;
              thing.eachCorner((corner) {
                final point = lens.of(corner);
                out = [
                  out,
                  inside.left - point.dx,
                  point.dx - inside.right,
                  inside.top - point.dy,
                  point.dy - inside.bottom,
                ].reduce(max);
              });
              // A knock may take a part of the room, never all of it.
              if (out < stage.shortestSide * 0.015) continue;
              final who = scene.things.indexOf(thing);
              faults["${tale.name}, answer $chosen, thing $who, second "
                      "${at.floor()}"] =
                  "${out.round()} too far at ${at.toStringAsFixed(1)}";
            }
          }
        }
      }
      expect(faults, isEmpty);

      // An answer goes on from any moment of the question with what follows.
      for (final tale in storyTales) {
        final framing = sceneOf(tale).framing;
        final question = tale.question!;
        Frame at(double at, int chosen) => framing.at(
          Take(at: at, life: 0, chosen: chosen),
          stage: stage,
          inside: inside,
        );
        final asked = at(question.until, 0);
        for (final other in [at(question.from, 0), at(question.until, 1)]) {
          expect(other.closer, moreOrLessEquals(asked.closer));
          expect(other.by, offsetMoreOrLessEquals(asked.by, epsilon: 0.01));
        }
      }
    });
  }
}

/// The world of the stories as the sign in page shows it in that window.
Future<StoryWorld> _worldOn(WidgetTester tester, Size size) async {
  await tester.pumpPanel(
    [window(size)],
    at: const PanelLocation.route(AuthRoute()),
    settle: false,
  );
  final world = find.byType(StoryWorld);
  await tester.eventually(() async {
    // The engine reads the picture of the world outside of the test's time.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(world, findsOneWidget);
  });
  return tester.widget(world);
}
