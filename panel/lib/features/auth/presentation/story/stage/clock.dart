part of "../story.dart";

/// The stories there are, in the order Widgetbook shows them.
const storyTales = <Tale>[
  LittlestGatekeeper(),
  TheBigOne(),
  AnkleDeep(),
  OneMoreBlock(),
];

/// The one clock of the stage. The world, the words and the editor all ask it
/// which story it is and how far it is.
///
/// It begins with any of its [tales], and tells all of them in any order before
/// it tells one again.
class StoryClock extends ChangeNotifier {
  StoryClock({
    this.tales = storyTales,
    Tale? tale,
    this._at = 0,
    this._chosen = 0,
    Random? random,
  }) : _random = random ?? Random() {
    _tale = tale ?? tales[_random.nextInt(tales.length)];
    _told.add(_tale);
  }

  final List<Tale> tales;
  final Random _random;

  /// What it told of this round.
  final _told = <Tale>{};
  late Tale _tale;
  Tale? _before;
  double _at;
  double _life = 0;
  int _chosen;
  bool _rests = false;

  /// When the typewriter began with what it does.
  double _does = 0;

  /// Lets the story wait for an answer, while somebody points at one.
  bool lingers = false;

  /// Changes only when something else shows in the words or the editor.
  late final moment = ValueNotifier(_momentNow());

  /// The story that is told now.
  Tale get tale => _tale;

  /// The one that went before, whose curtain opens over this one.
  Tale? get before => _before;

  /// How many seconds into the story it is.
  double get at => _at;

  /// The time that never stops, for what goes on all the time.
  double get life => _life;

  /// How long the typewriter does what it does now, in seconds.
  double get doingFor => _life - _does;

  /// The answer that is given, or that it gives by itself.
  int get chosen => _chosen;

  Take get take => Take(at: _at, life: _life, chosen: _chosen);

  void advance(Duration time) {
    final seconds = time.inMicroseconds / Duration.microsecondsPerSecond;
    _life += seconds;
    if (!(lingers && moment.value.asks)) _at += seconds;
    if (_at >= _tale.ends) {
      _at -= _tale.ends;
      _next();
    }
    _show();
  }

  void _next() {
    _before = _tale;
    if (_told.containsAll(tales)) _told.clear();
    final left = [
      for (final tale in tales)
        // The last one of a round never opens the next.
        if (tale != _tale && !_told.contains(tale)) tale,
    ];
    if (left.isNotEmpty) _tale = left[_random.nextInt(left.length)];
    _told.add(_tale);
    final answers = _tale.question?.answers.length ?? 1;
    // Somebody who sees a story again without answering sees its other end.
    _chosen = (_chosen + 1) % answers;
  }

  /// Answers for the player, as long as the story asks.
  void choose(int answer) {
    if (!moment.value.asks) return;
    _chosen = answer;
    if (!_rests) _at = _tale.question!.until;
    lingers = false;
    _show();
  }

  /// Stands still at the moment that tells the most: how it ended. An answer
  /// goes to its own ending.
  void rest() {
    _rests = true;
    _at = _tale.rests;
    _show();
  }

  StoryMoment _momentNow() => StoryMoment.of(_tale, _at, chosen: _chosen);

  void _show() {
    final now = _momentNow();
    if (now.doing != moment.value.doing) _does = _life;
    moment.value = _rests && _tale.question != null
        ? now.copyWith(asks: true, offers: true)
        : now;
    notifyListeners();
  }

  @override
  void dispose() {
    moment.dispose();
    super.dispose();
  }
}
