import "package:typewriter_panel/typewriter_panel.dart";

/// One line of words, or more when there is less room, that never jumps.
///
/// When a word goes to another line it fades out where it was and comes up
/// where it belongs, the words beside it make room, and what stands below
/// glides along. Of a new [text] only the words that differ change. It also
/// holds while the width itself is moving, which `AnimatedSize` does not: that
/// one jumps as soon as its child changes two frames in a row.
class GlidingText extends StatefulWidget {
  const GlidingText(this.text, {this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  State<GlidingText> createState() => _GlidingTextState();
}

class _GlidingTextState extends State<GlidingText>
    with SingleTickerProviderStateMixin {
  @override
  Widget build(BuildContext context) => _GlidingWords(
    vsync: this,
    still: MediaQuery.disableAnimationsOf(context),
    ink: context.colors.contentPrimary,
    child: Text(widget.text, style: widget.style),
  );
}

/// A [Wrap] whose children glide to another line, and below which everything
/// glides along.
class GlidingWrap extends StatefulWidget {
  const GlidingWrap({
    required this.children,
    this.spacing = 0,
    this.runSpacing = 0,
    super.key,
  });

  final double spacing;
  final double runSpacing;
  final List<Widget> children;

  @override
  State<GlidingWrap> createState() => _GlidingWrapState();
}

class _GlidingWrapState extends State<GlidingWrap>
    with SingleTickerProviderStateMixin {
  @override
  Widget build(BuildContext context) => _GlidingRuns(
    vsync: this,
    still: MediaQuery.disableAnimationsOf(context),
    spacing: widget.spacing,
    runSpacing: widget.runSpacing,
    children: widget.children,
  );
}

/// A length on a calm spring. It keeps its speed when its goal moves, so a goal
/// that moves in every frame is followed as smoothly as one that moves once.
final class _Glide {
  _Glide(this.goal) : now = goal;

  static const _pull = 17.0;

  double goal;
  double now;
  double _speed = 0;

  bool get arrived => now == goal;

  void arrive() {
    now = goal;
    _speed = 0;
  }

  void pass(double seconds) {
    if (arrived) return;
    final away = now - goal;
    final push = _speed + _pull * away;
    final left = exp(-_pull * seconds);
    now = goal + (away + push * seconds) * left;
    _speed = (_speed - push * _pull * seconds) * left;
    if ((now - goal).abs() < 0.05 && _speed.abs() < 1) arrive();
  }
}

/// Runs a clock for as long as something still glides.
mixin _GlidingClock on RenderObject {
  late final Ticker _ticker;
  Duration _before = Duration.zero;
  bool still = false;

  /// Lets [seconds] pass, and tells whether something still moves.
  bool pass(double seconds);

  void startClock(TickerProvider vsync) =>
      _ticker = vsync.createTicker((elapsed) {
        final seconds = (elapsed - _before).inMicroseconds / 1e6;
        _before = elapsed;
        if (!pass(seconds)) _ticker.stop();
        markNeedsLayout();
      });

  void glide() {
    if (_ticker.isActive) return;
    _before = Duration.zero;
    unawaited(_ticker.start());
  }

  @override
  void detach() {
    _ticker.stop();
    super.detach();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class _GlidingWords extends SingleChildRenderObjectWidget {
  const _GlidingWords({
    required this.vsync,
    required this.still,
    required this.ink,
    required super.child,
  });

  final TickerProvider vsync;
  final bool still;
  final Color ink;

  @override
  _RenderGlidingWords createRenderObject(BuildContext context) =>
      _RenderGlidingWords(ink: ink)
        ..still = still
        ..startClock(vsync);

  @override
  void updateRenderObject(BuildContext context, _RenderGlidingWords render) =>
      render
        ..still = still
        ..ink = ink;
}

/// A word where it is painted while something moves.
final class _Word {
  _Word(this.text, this.painter, Offset at) : x = _Glide(at.dx), y = at.dy;

  static const _comes = 0.24;
  static const _goes = 0.11;

  /// How soon it is gone when another word stands in its place. Two words
  /// painted over each other cannot be read.
  static const _yields = 4;

  final String text;
  final TextPainter painter;
  final _Glide x;

  /// The top of its line.
  final double y;
  double presence = 1;
  bool leaves = false;

  bool get rests => x.arrived && !leaves && presence == 1;
  bool get gone => leaves && presence == 0;

  void pass(double seconds) {
    x.pass(seconds);
    presence = leaves
        ? max(0, presence - seconds / _goes)
        : min(1, presence + seconds / _comes);
  }

  /// How much of it shows while [others] still make room for it.
  double shownBeside(Iterable<_Word> others) {
    var free = 1.0;
    for (final other in others) {
      if ((other.y - y).abs() >= 1) continue;
      final (width, theirs) = (painter.width, other.painter.width);
      final shared =
          min(x.now + width, other.x.now + theirs) - max(x.now, other.x.now);
      if (shared <= 0) continue;
      free = min(free, max(0, 1 - _yields * shared / min(width, theirs)));
    }
    return Curves.easeInOut.transform(presence) * free;
  }
}

class _RenderGlidingWords extends RenderProxyBox with _GlidingClock {
  _RenderGlidingWords({required this.ink});

  Color ink;

  _Glide? _height;
  final List<_Word> _words = [];
  final List<_Word> _leaving = [];

  /// What the words were laid out for, to leave them alone when nothing did.
  (InlineSpan, TextScaler, Size)? _for;

  @override
  void performLayout() {
    final paragraph = (child! as RenderParagraph)
      ..layout(constraints.loosen(), parentUsesSize: true);
    final height = (_height ??= _Glide(paragraph.size.height))
      ..goal = paragraph.size.height;
    final now = (paragraph.text, paragraph.textScaler, paragraph.size);
    if (_for != now) {
      final first = _for == null;
      _for = now;
      _follow(paragraph, animate: !first && !still);
    }
    if (still) height.arrive();
    if (_moves) glide();
    size = constraints.constrain(Size(paragraph.size.width, height.now));
  }

  bool get _moves =>
      !_height!.arrived ||
      _leaving.isNotEmpty ||
      _words.any((word) => !word.rests);

  void _follow(RenderParagraph paragraph, {required bool animate}) {
    final text = paragraph.text.toPlainText();
    final next = <_Word>[];
    for (final match in RegExp(r"\S+").allMatches(text)) {
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: match.start, extentOffset: match.end),
          )
          .firstOrNull;
      if (box == null) continue;
      final painter = TextPainter(
        text: TextSpan(text: match[0], style: paragraph.text.style),
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
      )..layout();
      next.add(_Word(match[0]!, painter, Offset(box.left, box.top)));
    }
    final before = [..._words];
    _words.clear();
    if (!animate) {
      for (final word in [...before, ..._leaving]) {
        word.painter.dispose();
      }
      _leaving.clear();
      _words.addAll(next);
      return;
    }

    final start = _same(before, next);
    final end = min(
      _same(before.reversed.toList(), next.reversed.toList()),
      min(before.length, next.length) - start,
    );
    final stayed = <_Word>{};
    for (final (index, word) in next.indexed) {
      final old = index < start
          ? before[index]
          : next.length - index <= end
          ? before[before.length - (next.length - index)]
          : null;
      if (old != null && (old.y - word.y).abs() < 1) {
        stayed.add(old);
        word
          ..presence = old.presence
          ..x.now = old.x.now
          ..x._speed = old.x._speed;
      } else {
        word.presence = 0;
      }
      _words.add(word);
    }
    for (final old in before) {
      if (stayed.contains(old) || old.presence == 0) {
        old.painter.dispose();
      } else {
        _leaving.add(old..leaves = true);
      }
    }
  }

  /// How many words [a] and [b] begin with that are the same.
  static int _same(List<_Word> a, List<_Word> b) {
    var same = 0;
    while (same < a.length && same < b.length && a[same].text == b[same].text) {
      same++;
    }
    return same;
  }

  @override
  bool pass(double seconds) {
    _height!.pass(seconds);
    for (final word in [..._words, ..._leaving]) {
      word.pass(seconds);
    }
    _leaving.removeWhere((word) {
      if (word.gone) word.painter.dispose();
      return word.gone;
    });
    return _moves;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_words.every((word) => word.rests) && _leaving.isEmpty) {
      super.paint(context, offset);
      return;
    }
    for (final (index, word) in [..._leaving, ..._words].indexed) {
      final shown = word.shownBeside(
        _words.skip(max(0, index - _leaving.length + 1)),
      );
      if (shown == 0) continue;
      final at = offset + Offset(word.x.now, word.y);
      if (shown == 1) {
        word.painter.paint(context.canvas, at);
        continue;
      }
      context.canvas.saveLayer(
        (at & word.painter.size).inflate(2),
        // Only how much of it is there counts for a layer.
        Paint()..color = ink.withValues(alpha: shown),
      );
      word.painter.paint(context.canvas, at);
      context.canvas.restore();
    }
  }

  @override
  void dispose() {
    for (final word in [..._words, ..._leaving]) {
      word.painter.dispose();
    }
    super.dispose();
  }
}

class _GlidingRuns extends Wrap {
  const _GlidingRuns({
    required this.vsync,
    required this.still,
    required super.spacing,
    required super.runSpacing,
    required super.children,
  }) : super(crossAxisAlignment: WrapCrossAlignment.center);

  final TickerProvider vsync;
  final bool still;

  @override
  _RenderGlidingRuns createRenderObject(BuildContext context) =>
      _RenderGlidingRuns(
          spacing: spacing,
          runSpacing: runSpacing,
          textDirection: Directionality.of(context),
        )
        ..still = still
        ..startClock(vsync);

  @override
  void updateRenderObject(BuildContext context, RenderWrap renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderGlidingRuns).still = still;
  }
}

class _RenderGlidingRuns extends RenderWrap with _GlidingClock {
  _RenderGlidingRuns({
    required super.spacing,
    required super.runSpacing,
    required super.textDirection,
  }) : super(crossAxisAlignment: WrapCrossAlignment.center);

  _Glide? _height;
  final Map<RenderBox, (_Glide, _Glide)> _places = {};

  @override
  void performLayout() {
    super.performLayout();
    final height = (_height ??= _Glide(size.height))..goal = size.height;
    if (still) height.arrive();
    final children = getChildrenAsList();
    _places.removeWhere((child, _) => !children.contains(child));
    for (final child in children) {
      final place = child.parentData! as WrapParentData;
      final (x, y) = _places.putIfAbsent(
        child,
        () => (_Glide(place.offset.dx), _Glide(place.offset.dy)),
      );
      x.goal = place.offset.dx;
      y.goal = place.offset.dy;
      if (still) {
        x.arrive();
        y.arrive();
      }
      // Pressed, pointed at and read out where it is shown.
      place.offset = Offset(x.now, y.now);
    }
    if (_moves) glide();
    size = constraints.constrain(Size(size.width, height.now));
  }

  bool get _moves =>
      !_height!.arrived ||
      _places.values.any((place) => !place.$1.arrived || !place.$2.arrived);

  @override
  bool pass(double seconds) {
    _height!.pass(seconds);
    for (final (x, y) in _places.values) {
      x.pass(seconds);
      y.pass(seconds);
    }
    return _moves;
  }
}
