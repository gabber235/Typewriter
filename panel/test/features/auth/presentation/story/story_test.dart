import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  StoryClock clockOf(StoryClock clock) {
    addTearDown(clock.dispose);
    return clock;
  }

  void pass(StoryClock clock, double seconds) {
    for (var i = 0; i < seconds / 0.016; i++) {
      clock.advance(_frame);
    }
  }

  for (final tale in storyTales) {
    group(tale.name, () {
      test("whoever speaks can be read, and never two at a time", () {
        for (final (index, line) in tale.lines.indexed) {
          final typed = Iterable.generate(
            1000,
            (i) => line.from + i * 0.016,
          ).firstWhere((at) => line.lettersAt(at) == line.text.length);
          expect(line.until - typed, greaterThan(0.7), reason: line.text);
          if (index == 0) continue;
          expect(line.from, greaterThanOrEqualTo(tale.lines[index - 1].until));
        }
      });

      test("the picture without motion has no half sentence", () {
        final moment = StoryMoment.of(tale, tale.rests, chosen: 0);
        if (moment.line case final line?) {
          expect(moment.letters, tale.lines[line].text.length);
        }
      });

      test("everything has its turn before the story ends", () {
        void inOrder(Iterable<double> turns) {
          expect(turns, isSorted<num>());
          expect(turns.last, lessThan(tale.ends));
        }

        inOrder(tale.cards.map((card) => card.from));
        inOrder(tale.acts.map((act) => act.from));
        inOrder(tale.lines.map((line) => line.from));
        inOrder(tale.moments.values);
        expect(tale.rests, lessThan(tale.ends));
      });

      test("no card is there while the curtain is", () {
        StoryMoment at(double time) => StoryMoment.of(tale, time, chosen: 0);
        expect(at(0).card, isNull);
        expect(at(tale.ends - 0.1).card, isNull);
        expect(at(1).card, 0);
      });

      test("the answers go away once one of them is given", () {
        final question = tale.question!;
        bool offers(double time) =>
            StoryMoment.of(tale, time, chosen: 0).offers;
        expect(offers(question.from - 0.1), isFalse);
        expect(offers(question.from + 0.1), isTrue);
        expect(offers(question.until + 0.1), isTrue);
        expect(offers(question.until + 1), isFalse);
      });

      test("either answer can be given, and only while it is asked", () {
        final question = tale.question!;
        for (var answer = 0; answer < question.answers.length; answer++) {
          final early = clockOf(StoryClock(tales: [tale], at: 0.5))
            ..choose(answer);
          expect(early.at, 0.5);
          expect(early.moment.value.chosen, isNull);

          final clock = clockOf(
            StoryClock(tales: [tale], at: question.from + 0.5),
          )..choose(answer);
          expect(clock.moment.value.chosen, answer);
          expect(clock.at, question.until);
        }
      });
    });
  }

  group("the clock", () {
    final tale = storyTales.first;
    final question = tale.question!;

    test("begins with any story", () {
      final tales = [for (var i = 0; i < 3; i++) _ShortTale("$i")];
      final firsts = {
        for (var seed = 0; seed < 20; seed++)
          clockOf(StoryClock(tales: tales, random: Random(seed))).tale,
      };
      expect(firsts, tales.toSet());
    });

    test("tells every story once before it tells one again", () {
      final tales = [for (var i = 0; i < 4; i++) _ShortTale("$i")];
      for (var seed = 0; seed < 20; seed++) {
        final clock = clockOf(StoryClock(tales: tales, random: Random(seed)));
        final told = [clock.tale];
        while (told.length < tales.length * 5) {
          pass(clock, 4);
          expect(clock.before, told.last);
          expect(clock.tale, isNot(told.last));
          told.add(clock.tale);
        }
        for (final round in told.slices(tales.length)) {
          expect(round.toSet(), tales.toSet());
        }
      }
    });

    test("tells the only story over again, with the other answer", () {
      final clock = clockOf(StoryClock(tales: [tale], at: question.from));
      pass(clock, question.until - question.from + 1);
      expect(clock.moment.value.chosen, 0);
      pass(clock, tale.ends);
      expect(clock.moment.value.chosen, 1);
    });

    test("waits for somebody who points at the answers", () {
      final clock = clockOf(StoryClock(tales: [tale], at: question.from + 0.5))
        ..lingers = true;
      final life = clock.life;
      pass(clock, 20);
      expect(clock.moment.value.asks, isTrue);
      expect(clock.life - life, closeTo(20, 0.1));
      clock.lingers = false;
      pass(clock, question.until - question.from);
      expect(clock.moment.value.chosen, isNotNull);
    });
  });
}

/// A story of a few seconds in which nothing happens.
class _ShortTale extends Fake implements Tale {
  _ShortTale(this.name);

  @override
  final String name;
  @override
  double get ends => 4;
  @override
  Question? get question => null;
  @override
  List<Line> get lines => const [];
  @override
  Task? get task => null;
  @override
  List<From<TypewriterAct>> get acts => const [From(0, TypewriterAct.idle)];
  @override
  List<From<CardBuilder>> get cards => [From(0, (_) => const SizedBox())];
}
