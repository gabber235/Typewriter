import "package:typewriter_panel/typewriter_panel.dart";

/// Tells at a button that a person has to hold it, what that does, and how far
/// the hold is.
///
/// What a person reads never moves. Everything around it may.
class HoldHint extends StatelessWidget {
  const HoldHint({
    required this.hold,
    required this.label,
    required this.color,
    required this.progress,
    required this.spent,
    required this.shown,
    required this.child,
    this.slipped = false,
    this.side = CardSide.above,
    super.key,
  });

  final ButtonHold hold;
  final String label;

  /// Whether a person just let go too soon, and has to know to go on longer.
  final bool slipped;
  final Color color;
  final Animation<double> progress;

  /// Above zero just after the button acted. The card stays full as it leaves.
  final Animation<double> spent;
  final bool shown;
  final CardSide side;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final moment = _Moment(hold.weight, progress, spent, still: still);
    return PointingPortal(
      shown: shown,
      side: side,
      ink: _Pour(moment, color),
      card: _Poured(
        moment: moment,
        color: color.readableOn(color, contrast: 6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space4,
            vertical: context.spacing.space3,
          ),
          // The color behind the words changes, so theirs stays plain.
          child: _HoldWords(hold: hold, label: label, slipped: slipped),
        ),
      ),
      child: child,
    );
  }
}

/// How far a hold is at this moment, for what draws it.
final class _Moment {
  _Moment(this.weight, this._progress, this._spent, {required this.still});

  final HoldWeight weight;
  final Animation<double> _progress;
  final Animation<double> _spent;

  /// Whether a person asked for no motion.
  final bool still;

  late final Listenable changes = Listenable.merge([_progress, _spent]);

  bool get acted => _spent.value > 0;
  double get passed => acted ? 1 : _progress.value;
  double get filled => weight.filled(passed);
  double get seconds => passed * weight.time.inMilliseconds / 1000;

  /// How hard the last lock still rings, from one down to zero.
  double get ringing {
    if (still || acted) return 0;
    final since = weight.sinceShut(passed);
    return since == null ? 0 : max(0, 1 - since / 0.4);
  }

  /// Whether [other] draws the same.
  bool isSame(_Moment other) =>
      weight == other.weight &&
      _progress == other._progress &&
      _spent == other._spent &&
      still == other.still;
}

class _HoldWords extends StatelessWidget {
  const _HoldWords({
    required this.hold,
    required this.label,
    required this.slipped,
  });

  final ButtonHold hold;
  final String label;
  final bool slipped;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          hold.ask(label, slipped: slipped),
          // A name can be of any length, and what happens has to stay in sight.
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: texts.titleSmall!.copyWith(color: colors.contentPrimary),
        ),
        if (hold.outcome.isNotEmpty)
          Text(
            hold.outcome,
            style: texts.bodyMedium!.copyWith(color: colors.contentPrimary),
          ),
      ],
    );
  }
}

/// How far the color has run from the [tip] over a card of [size].
Path _poured(_Moment moment, Size size, Offset tip) {
  final reach = _reach(size, tip);
  final radius = moment.filled * (reach + _Pour.wave);
  if (moment.still || moment.filled >= 1) {
    return Path()..addOval(Rect.fromCircle(center: tip, radius: radius));
  }
  // The front rolls like something thick. It calms down as it fills the card.
  final height = _Pour.wave * min(1, radius / 160);
  final path = Path();
  const steps = 90;
  for (var step = 0; step < steps; step++) {
    final angle = step / steps * 2 * pi;
    final roll =
        sin(angle * 6 + moment.seconds * 4) * 0.6 +
        sin(angle * 10 - moment.seconds * 6) * 0.4;
    final at = tip + Offset.fromDirection(angle, radius + roll * height);
    step == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
  }
  return path..close();
}

double _reach(Size size, Offset tip) => [
  Offset.zero,
  Offset(size.width, 0),
  Offset(0, size.height),
  Offset(size.width, size.height),
].map((corner) => (corner - tip).distance).max;

/// Fills a card from its tip, as if the button ran over into it.
final class _Pour extends CardInk {
  _Pour(this.moment, this.color) : super(moment.changes);

  final _Moment moment;
  final Color color;

  static const wave = 4.0;

  @override
  double get swell {
    if (moment.still) return 0;
    if (moment.acted) return 5;
    return 2.5 * moment.passed + 5 * moment.ringing * moment.ringing;
  }

  @override
  void paint(Canvas canvas, Size size, Offset tip) {
    final reach = _reach(size, tip);
    final radius = moment.filled * reach;
    // Where each lock lies tells how heavy the button is before the hold.
    final locks = moment.weight.locks;
    for (var lock = 1; lock < locks; lock++) {
      canvas.drawCircle(
        tip,
        reach * lock / locks,
        Paint()
          ..color = color.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    final glow = radius + 40;
    canvas
      ..drawCircle(
        tip,
        glow,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.24),
              color.withValues(alpha: 0.24),
              color.withValues(alpha: 0),
            ],
            stops: [0, radius / glow, 1],
          ).createShader(Rect.fromCircle(center: tip, radius: glow)),
      )
      ..drawPath(_poured(moment, size, tip), Paint()..color = color);
    final ringing = moment.ringing;
    if (ringing <= 0) return;
    canvas.drawCircle(
      tip,
      radius + (1 - ringing) * 110,
      Paint()
        ..color = color.withValues(alpha: 0.45 * ringing)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 + 6 * ringing,
    );
  }

  @override
  bool isSame(CardInk other) =>
      other is _Pour && other.color == color && other.moment.isSame(moment);
}

/// Shows its child in [color] where the card is filled.
class _Poured extends SingleChildRenderObjectWidget {
  const _Poured({required this.moment, required this.color, super.child});

  final _Moment moment;
  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPoured(moment, color, CardPlace.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderPoured).follow(
    moment,
    color,
    CardPlace.of(context),
  );
}

final class _RenderPoured extends RenderProxyBox {
  _RenderPoured(this._moment, this._color, this._place);

  _Moment _moment;
  Color _color;
  CardPlace _place;

  void follow(_Moment moment, Color color, CardPlace place) {
    if (attached) _moment.changes.removeListener(markNeedsPaint);
    _moment = moment;
    _color = color;
    _place = place;
    if (attached) _moment.changes.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _moment.changes.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _moment.changes.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_moment.filled <= 0) return;
    context.canvas
      ..save()
      ..clipPath(_poured(_moment, size, _place.tip(size)).shift(offset))
      ..saveLayer(
        offset & size,
        Paint()..colorFilter = ColorFilter.mode(_color, BlendMode.srcIn),
      );
    super.paint(context, offset);
    context.canvas
      ..restore()
      ..restore();
  }
}
