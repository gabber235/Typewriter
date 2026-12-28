part of "../story.dart";

/// Something that begins at a moment and lasts until the next of its kind.
class From<T> {
  const From(this.from, this.value);

  final double from;
  final T value;

  /// Which of [cues] it is at that moment. The first is there from the start.
  static int indexAt<T>(List<From<T>> cues, double at) {
    var index = 0;
    while (index + 1 < cues.length && at >= cues[index + 1].from) {
      index++;
    }
    return index;
  }
}

/// What somebody says, and where that is written.
class Line {
  const Line(
    this.text, {
    required this.from,
    required this.until,
    required this.above,
    this.tail = 0.5,
    this.loud = false,
    this.seen,
    this.other,
  });

  final String text;

  /// What they say instead after the second answer.
  final String? other;
  final double from;
  final double until;

  /// Right above the head of who says it.
  final Spot above;

  /// Which part of it is over that point, from its left to its right.
  final double tail;

  /// Whether it is shouted: larger, and all at once.
  final bool loud;

  /// How the world is seen meanwhile, when that is not as in the rest of the
  /// story.
  final Shot? seen;

  static const _letter = 0.055;

  String textAfter(int? chosen) => chosen == 1 ? other ?? text : text;

  int lettersAt(double at) => loud
      ? text.length
      : ((at - from) / _letter).floor().clamp(
          0,
          max(text.length, other?.length ?? 0),
        );
}

/// What the player is asked. A person can answer; if nobody does the story goes
/// on by itself.
class Question {
  const Question(this.answers, {required this.from, required this.until});

  final List<String> answers;
  final double from;

  /// When the answer is given.
  final double until;
}

/// A quest of the player, which shows in the corner as the game shows an
/// advancement.
class Task {
  const Task(
    this.text, {
    required this.icon,
    required this.from,
    required this.done,
    required this.until,
  });

  final String text;

  /// The drawing next to it, by its name on the sheet with all pixels.
  final String icon;
  final double from;
  final double done;
  final double until;
}

/// Builds a piece of the editor, which plays along with the clock.
typedef CardBuilder = Widget Function(StoryClock clock);

/// One story that sells one strength of Typewriter.
///
/// A story is one file: its beats, what is said, what the editor next to the
/// typewriter shows, and a [Scene] with its set, its cast and its camera. All of
/// it follows from the time alone, so it can be shown from any moment on.
abstract class Tale {
  const Tale();

  /// What it is called in Widgetbook.
  String get name;

  /// How long it lasts, in seconds.
  double get ends;

  /// The moments somebody can start from, by what happens there.
  Map<String, double> get moments;

  /// The moment that tells the most in one picture, for who wants no motion.
  double get rests;

  Question? get question => null;
  List<Line> get lines;
  Task? get task => null;

  /// What the typewriter does.
  List<From<TypewriterAct>> get acts;

  /// The pieces of the editor, each of which shows how what happens in the
  /// world at that time is made.
  List<From<CardBuilder>> get cards;

  /// What hides the world while this story goes over into the next.
  Curtain get curtain;

  /// How the world is seen while somebody speaks. Words stay there, also while
  /// the camera breathes.
  Shot get talks;

  Scene scene(Pixels pixels);
}

/// What the words in the world and the editor show at one moment.
@freezed
abstract class StoryMoment with _$StoryMoment {
  const factory StoryMoment({
    required Tale tale,

    /// Which card of the editor. While one story goes over into the next there is
    /// none, so the one of a story never tells the time of another.
    required int? card,

    /// What the typewriter does.
    required TypewriterAct doing,

    /// Which line is said, and how many of its letters.
    int? line,
    @Default(0) int letters,

    /// Whether the player can answer.
    @Default(false) bool asks,

    /// Whether the answers show. One that is given does so for a moment.
    @Default(false) bool offers,

    /// The answer that was given.
    int? chosen,

    /// Whether the task of the player is done, while it shows.
    bool? done,
  }) = _StoryMoment;

  factory StoryMoment.of(Tale tale, double at, {required int chosen}) {
    final question = tale.question;
    final task = tale.task;
    final asks = question != null && at >= question.from && at < question.until;
    final answered = question != null && at >= question.until;
    final line = tale.lines.indexWhere(
      (line) => at >= line.from && at < line.until,
    );
    final acts = tale.acts;
    return StoryMoment(
      tale: tale,
      card: at < comes || at > tale.ends - leaves
          ? null
          : From.indexAt(tale.cards, at),
      doing: acts[From.indexAt(acts, at)].value,
      line: line < 0 ? null : line,
      letters: line < 0 ? 0 : tale.lines[line].lettersAt(at),
      asks: asks,
      offers:
          question != null &&
          at >= question.from &&
          at < question.until + lingers,
      chosen: answered ? chosen : null,
      done: task == null || at < task.from || at >= task.until
          ? null
          : at >= task.done,
    );
  }

  /// How long after the beginning the first card comes, and how long before the
  /// end the last one leaves: as the curtain opens and closes.
  static const comes = 0.35;
  static const leaves = 0.55;

  /// How long an answer that is given stays.
  static const lingers = 0.5;
}
