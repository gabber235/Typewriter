import "package:typewriter_panel/typewriter_panel.dart";

part "story.freezed.dart";

/// What the world does. Each is a part with the same name in the file that
/// `tools/story_world` makes, and starts where the one before it ends.
enum StoryScene { waiting, asking, giving, lighting, night, evening }

/// The kinds of things a person builds with Typewriter, in the order they are
/// told.
enum StoryPiece { conversation, quest, cutscene }

/// One page as it comes out of the typewriter.
@freezed
abstract class StoryPage with _$StoryPage {
  const factory StoryPage({
    required StoryPiece piece,

    /// Who says it, or what it is.
    required String heading,
    required String text,

    /// What the player can answer.
    @Default(<String>[]) List<String> choices,
  }) = _StoryPage;

  const StoryPage._();

  /// How many letters there are to type.
  int get letters =>
      choices.fold(text.length, (sum, choice) => sum + choice.length);
}

/// What the page and the game show at one moment.
@freezed
abstract class StoryMoment with _$StoryMoment {
  const factory StoryMoment({
    StoryPage? page,

    /// How many letters of the page are typed.
    @Default(0) int written,

    /// Whether the typewriter types right now.
    @Default(false) bool typing,

    /// Whether the player can choose.
    @Default(false) bool asks,

    /// The choice that was made.
    int? chosen,

    /// How many lamps burn.
    @Default(0) int lamps,

    /// Whether the cutscene plays.
    @Default(false) bool plays,
  }) = _StoryMoment;
}

/// How long after the start of [StoryScene.lighting] each lamp burns.
const lampsLitAfter = [
  Duration(milliseconds: 1733),
  Duration(milliseconds: 3533),
  Duration(milliseconds: 5100),
];

const _letter = Duration(milliseconds: 60);

/// How long a choice shows as made before it is answered.
const _choiceShows = Duration(milliseconds: 600);

const _asked = StoryPage(
  piece: StoryPiece.conversation,
  heading: "Old Tobin",
  text: "The lamps went out.\nWill you light them?",
  choices: ["I will", "What if I trip?"],
);
const _answers = [
  StoryPage(
    piece: StoryPiece.conversation,
    heading: "Old Tobin",
    text: "Good. Take my torch.",
  ),
  StoryPage(
    piece: StoryPiece.conversation,
    heading: "Old Tobin",
    text: "Then you need my torch.",
  ),
];
const _quest = StoryPage(
  piece: StoryPiece.quest,
  heading: "Quest",
  text: "Light the three lamps",
);
const _cutscene = StoryPage(
  piece: StoryPiece.cutscene,
  heading: "Cutscene",
  text: "Night falls. The village glows again.",
);

/// A stretch of the story in which one thing is typed or happens.
enum _Beat {
  arrives(900, StoryScene.waiting),
  asks(3000, StoryScene.asking),
  chooses(4600, StoryScene.asking),
  answers(1900, StoryScene.asking),
  gives(2300, StoryScene.giving),
  sendsOff(1900, StoryScene.giving),
  lights(7200, StoryScene.lighting),
  setsScene(2900, StoryScene.lighting),
  nightFalls(9500, StoryScene.night),
  startsAgain(2200, StoryScene.evening);

  const _Beat(this._lasts, this.scene);

  final int _lasts;
  final StoryScene scene;

  Duration get lasts => Duration(milliseconds: _lasts);
}

/// How long the story takes before it starts again.
final storyLasts = _startOf(_Beat.values.length);

Duration _startOf(int beat) => _Beat.values
    .take(beat)
    .fold(Duration.zero, (sum, beat) => sum + beat.lasts);

/// The same moment of the first time through.
Duration _within(Duration at) =>
    Duration(microseconds: at.inMicroseconds % storyLasts.inMicroseconds);

({_Beat beat, Duration time}) _beatAt(Duration at) {
  var time = _within(at);
  for (final beat in _Beat.values) {
    if (time < beat.lasts) return (beat: beat, time: time);
    time -= beat.lasts;
  }
  throw StateError("The story has no beat at $at");
}

/// What the world does [at] this time, and for how long already.
({StoryScene scene, Duration time}) worldAt(Duration at) {
  final (:beat, :time) = _beatAt(at);
  final before = _Beat.values
      .take(beat.index)
      .where((other) => other.scene == beat.scene);
  return (
    scene: beat.scene,
    time: before.fold(time, (sum, other) => sum + other.lasts),
  );
}

/// When everything a piece shows is there: the player can answer, the first
/// lamp burns, or the night falls.
Duration inFullView(StoryPiece piece) => switch (piece) {
  StoryPiece.conversation =>
    _startOf(_Beat.chooses.index) +
        _letter * (_asked.letters - _asked.text.length + 1),
  StoryPiece.quest => _startOf(_Beat.lights.index) + lampsLitAfter.first,
  StoryPiece.cutscene =>
    _startOf(_Beat.nightFalls.index) + const Duration(seconds: 1),
};

/// What shows [at] this time, when a person [chosen] an answer or nobody did.
StoryMoment storyAt(Duration at, {int? chosen}) {
  final (:beat, :time) = _beatAt(at);
  final page = switch (beat) {
    _Beat.arrives || _Beat.startsAgain => null,
    // The choices are there from the start, only not typed yet.
    _Beat.asks || _Beat.chooses => _asked,
    _Beat.answers || _Beat.gives => _answers[chosen ?? 0],
    _Beat.sendsOff || _Beat.lights => _quest,
    _Beat.setsScene || _Beat.nightFalls => _cutscene,
  };
  if (page == null) return const StoryMoment();
  final typed = time.inMicroseconds ~/ _letter.inMicroseconds;
  final (from, to) = switch (beat) {
    _Beat.asks => (0, page.text.length),
    _Beat.chooses => (page.text.length, page.letters),
    _Beat.answers || _Beat.sendsOff || _Beat.setsScene => (0, page.letters),
    _ => (page.letters, page.letters),
  };
  final written = min(to, from + typed);
  final made = beat == _Beat.chooses && time >= beat.lasts - _choiceShows;
  return StoryMoment(
    page: page,
    written: written,
    typing: written < to,
    asks: beat == _Beat.chooses && !made && written == to,
    chosen: made ? chosen ?? 0 : null,
    lamps: switch (beat) {
      _Beat.lights => lampsLitAfter.where((lit) => time >= lit).length,
      _Beat.setsScene || _Beat.nightFalls => lampsLitAfter.length,
      _ => 0,
    },
    plays: beat == _Beat.nightFalls,
  );
}

/// The one clock of the story. The page and the world both ask it what shows.
class StoryClock extends ChangeNotifier {
  StoryClock({this._at = Duration.zero});

  Duration _at;
  int? _chosen;

  /// How much longer than told the world is in its scene.
  Duration _held = Duration.zero;

  /// Changes only when something else shows.
  late final moment = ValueNotifier(storyAt(_at));

  ({StoryScene scene, Duration time}) get world {
    final (:scene, :time) = worldAt(_at);
    return (scene: scene, time: time + _held);
  }

  /// Lets [time] pass. While the story is [held] it finishes what it does, and
  /// goes no further; the world lives on.
  void advance(Duration time, {bool held = false}) {
    final (:beat, time: gone) = _beatAt(_at);
    final left = beat.lasts - gone - const Duration(microseconds: 1);
    final step = held && time > left ? left : time;
    _held += time - step;
    final scene = beat.scene;
    _show(_at + step);
    if (_beatAt(_at).beat.scene != scene) _held = Duration.zero;
    notifyListeners();
  }

  /// Answers for the player, as long as the story asks.
  void choose(int choice) {
    if (!moment.value.asks) return;
    _chosen = choice;
    _show(_startOf(_Beat.chooses.index) + _Beat.chooses.lasts - _choiceShows);
    notifyListeners();
  }

  /// Stands still at the moment that tells the most: a question is asked, and
  /// the player can answer.
  void rest() {
    _held = Duration.zero;
    _show(inFullView(StoryPiece.conversation));
    notifyListeners();
  }

  void _show(Duration at) {
    if (at >= storyLasts) _chosen = null;
    _at = _within(at);
    moment.value = storyAt(_at, chosen: _chosen);
  }

  @override
  void dispose() {
    moment.dispose();
    super.dispose();
  }
}
