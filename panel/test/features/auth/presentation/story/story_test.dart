import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/beats.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  /// Every moment of one time through, a frame apart.
  Iterable<(double, StoryMoment)> watched({int chosen = 0}) sync* {
    for (var at = 0.0; at < Beats.ends; at += 0.016) {
      yield (at, storyAt(at, chosen: chosen));
    }
  }

  test("every card of the editor has its turn, and none comes back", () {
    final cards = <StoryCard>[];
    for (final (_, moment) in watched()) {
      if (cards.lastOrNull != moment.card) cards.add(moment.card);
    }
    expect(cards, StoryCard.values);
  });

  test("what somebody says is typed first, and stays to be read", () {
    for (final chosen in [0, 1]) {
      StoryMoment? before;
      var since = 0.0;
      for (final (at, moment) in watched(chosen: chosen)) {
        if (moment.says?.text != before?.says?.text) {
          if (before?.says case final said?) {
            expect(at - since, greaterThan(1), reason: said.text);
          }
          since = at;
        }
        before = moment;
      }
    }
  });

  test("the answers can only be given while the story asks", () {
    for (final (at, moment) in watched()) {
      expect(moment.asks, at >= Beats.asks && at < Beats.chosen);
      if (moment.asks) expect(moment.chosen, isNull);
      if (at >= Beats.chosen) expect(moment.chosen, 0);
    }
  });

  group("the clock", () {
    StoryClock clockAt(double at) {
      final clock = StoryClock(at: at);
      addTearDown(clock.dispose);
      return clock;
    }

    void pass(StoryClock clock, double seconds) {
      for (var i = 0; i < seconds / 0.016; i++) {
        clock.advance(_frame);
      }
    }

    test("goes on with the answer of a person at once", () {
      final clock = clockAt(Beats.asks + 0.5)..choose(1);
      expect(clock.moment.value.chosen, 1);
      expect(clock.at, Beats.chosen);
      pass(clock, 3);
      expect(clock.chosen, 1);
    });

    test("takes no answer when nothing is asked", () {
      final clock = clockAt(1)..choose(1);
      expect(clock.at, 1);
      expect(clock.moment.value.chosen, isNull);
    });

    test("answers by itself, and the other way the next time", () {
      final clock = clockAt(Beats.asks);
      pass(clock, Beats.chosen - Beats.asks + 1);
      expect(clock.moment.value.chosen, 0);
      pass(clock, Beats.ends);
      expect(clock.moment.value.chosen, 1);
    });

    test("waits for somebody who points at the answers", () {
      final clock = clockAt(Beats.asks + 0.5)..lingers = true;
      final life = clock.life;
      pass(clock, 20);
      expect(clock.moment.value.asks, isTrue);
      expect(clock.life - life, closeTo(20, 0.1));
      clock.lingers = false;
      pass(clock, Beats.chosen - Beats.asks);
      expect(clock.moment.value.chosen, isNotNull);
    });

    test("at rest it shows the ending of either answer", () {
      final clock = clockAt(0)..rest();
      expect(clock.moment.value.card, StoryCard.scene);
      expect(clock.moment.value.asks, isTrue);
      clock.choose(1);
      expect(clock.chosen, 1);
      expect(clock.at, StoryMoments.title.at);
      expect(clock.moment.value.asks, isTrue);
    });
  });
}
