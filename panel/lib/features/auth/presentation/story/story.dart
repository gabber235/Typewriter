import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "beats.dart";
part "story_card.dart";
part "story_colors.dart";
part "story_stage.dart";
part "story_words.dart";
part "story_world.dart";
part "world/boxes.dart";
part "world/cast.dart";
part "world/director.dart";
part "world/director_player.dart";
part "world/director_things.dart";
part "world/director_zombies.dart";
part "world/lens.dart";
part "world/light.dart";
part "world/mine.dart";
part "world/pixels.dart";
part "world/troupe.dart";
part "world/world_painter.dart";
part "story.freezed.dart";
part "story.g.dart";

/// The piece of the editor next to the typewriter, in the order they come. Each
/// shows how what happens in the world at that time is made.
enum StoryCard { rule, dialogue, options, action, quest, formula, scene }

/// Who says something in the world.
enum StorySpeaker { pip, mum }

/// The moments of the story a person can start from.
enum StoryMoments {
  opening(0),
  boo(Beats.boo - 0.4),
  answers(Beats.asks + 0.4),
  escape(Beats.scare - 0.5),
  quest(Beats.ticks - 0.5),
  gate(Beats.glows),
  chicken(Beats.rises),
  title(Beats.title + 1.3),
  charge(Beats.charge - 0.3);

  const StoryMoments(this.at);

  final double at;
}

/// What somebody says, and how many of its letters are said.
@freezed
abstract class StoryLine with _$StoryLine {
  const factory StoryLine({
    required StorySpeaker by,
    required String text,
    required int letters,

    /// Whether it is shouted.
    @Default(false) bool loud,
  }) = _StoryLine;
}

/// What the words in the world and the editor show at one moment.
@freezed
abstract class StoryMoment with _$StoryMoment {
  const factory StoryMoment({
    required StoryCard card,
    StoryLine? says,

    /// Whether the player can answer.
    @Default(false) bool asks,

    /// The answer that was given.
    int? chosen,

    /// How often the little one scared somebody, while that shows.
    int? scared,

    /// What the typewriter does.
    @Default(TypewriterAct.idle) TypewriterAct doing,
  }) = _StoryMoment;
}

/// What the player can answer.
const storyAnswers = ["Hide in the cart!", "Build straight up!"];

/// The lines of the dialogue.
const pipSays = "boo.";
const mumSays = "It's his first day.";

const _letter = 0.055;

StoryLine? _saysAt(double at, {required bool answered}) {
  StoryLine line(StorySpeaker by, String text, double from) => StoryLine(
    by: by,
    text: text,
    letters: ((at - from) / _letter).floor().clamp(0, text.length),
  );
  if (at >= Beats.scare && at < Beats.scare + 1.7) {
    return const StoryLine(
      by: StorySpeaker.pip,
      text: "BOO!",
      letters: 4,
      loud: true,
    );
  }
  if (at >= Beats.boo && at < Beats.whisper) {
    return line(StorySpeaker.pip, pipSays, Beats.boo);
  }
  if (at >= Beats.whisper + 0.25 && !answered) {
    return line(StorySpeaker.mum, mumSays, Beats.whisper + 0.25);
  }
  return null;
}

/// What shows [at] this time, when the answer is [chosen].
StoryMoment storyAt(double at, {required int chosen}) {
  final answered = at >= Beats.chosen;
  return StoryMoment(
    card: switch (at) {
      < Beats.boo - 0.6 => StoryCard.rule,
      < Beats.whisper - 0.1 => StoryCard.dialogue,
      < Beats.chosen + 0.5 => StoryCard.options,
      < Beats.ticks - 0.6 => StoryCard.action,
      < Beats.glows - 0.4 => StoryCard.quest,
      < Beats.cutscene => StoryCard.formula,
      _ => StoryCard.scene,
    },
    says: _saysAt(at, answered: answered),
    asks: at >= Beats.asks && !answered,
    chosen: answered ? chosen : null,
    scared: at < Beats.ticks - 0.6 || at >= Beats.cutscene - 0.4
        ? null
        : (at < Beats.ticks ? 0 : 1),
    doing: switch (at) {
      < Beats.shadow => TypewriterAct.writing,
      < Beats.pipComes + 0.3 => TypewriterAct.surprised,
      < Beats.boo + 0.4 => TypewriterAct.writing,
      < Beats.whisper => TypewriterAct.idle,
      < Beats.asks => TypewriterAct.writing,
      < Beats.chosen => TypewriterAct.pointingRight,
      < Beats.scare => TypewriterAct.writing,
      < Beats.ticks => TypewriterAct.idle,
      < Beats.glows - 0.4 => TypewriterAct.succeeded,
      < Beats.opens => TypewriterAct.thinking,
      < Beats.cutscene => TypewriterAct.idle,
      < Beats.rises => TypewriterAct.writing,
      < Beats.mounts => TypewriterAct.idle,
      < Beats.title + 0.6 => TypewriterAct.surprised,
      < Beats.charge + 0.2 => TypewriterAct.proud,
      _ => TypewriterAct.hiding,
    },
  );
}

/// The one clock of the story. The world, the words and the editor all ask it
/// what time it is.
class StoryClock extends ChangeNotifier {
  StoryClock({this._at = 0, this._chosen = 0});

  double _at;
  double _life = 0;
  int _chosen;
  bool _rests = false;

  /// Lets the story wait for an answer, while somebody points at one.
  bool lingers = false;

  /// Changes only when something else shows in the words or the editor.
  late final moment = ValueNotifier(storyAt(_at, chosen: _chosen));

  /// How many seconds into the story it is.
  double get at => _at;

  /// The time that never stops, for what goes on all the time.
  double get life => _life;

  /// The answer that is given, or that it gives by itself.
  int get chosen => _chosen;

  void advance(Duration time) {
    final seconds = time.inMicroseconds / Duration.microsecondsPerSecond;
    _life += seconds;
    if (!(lingers && moment.value.asks)) _at += seconds;
    if (_at >= Beats.ends) {
      _at %= Beats.ends;
      _chosen = 1 - _chosen;
    }
    _show();
  }

  /// Answers for the player, as long as the story asks.
  void choose(int answer) {
    if (!moment.value.asks) return;
    _chosen = answer;
    if (!_rests) _at = Beats.chosen;
    lingers = false;
    _show();
  }

  /// Stands still at the moment that tells the most: how it ended. An answer
  /// goes to its own ending.
  void rest() {
    _rests = true;
    _at = StoryMoments.title.at;
    _show();
  }

  void _show() {
    final now = storyAt(_at, chosen: _chosen);
    moment.value = _rests ? now.copyWith(asks: true) : now;
    notifyListeners();
  }

  @override
  void dispose() {
    moment.dispose();
    super.dispose();
  }
}
