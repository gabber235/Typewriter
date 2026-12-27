import "package:typewriter_panel/typewriter_panel.dart";

/// How the card of a hold shows how far it is.
enum HoldCardLook {
  /// The color runs out of the button, through the tip, and fills the card.
  pour,

  /// A ring closes around the icon of the action, beside the words.
  ring,
}

/// Chooses the [HoldCardLook] below it.
class HoldCardLooks extends InheritedWidget {
  const HoldCardLooks({required this.look, required super.child, super.key});

  final HoldCardLook look;

  static HoldCardLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoldCardLooks>()?.look ??
      HoldCardLook.pour;

  @override
  bool updateShouldNotify(HoldCardLooks old) => old.look != look;
}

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
    this.icon,
    this.side = CardSide.above,
    super.key,
  });

  final ButtonHold hold;
  final String label;
  final Widget? icon;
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
    switch (HoldCardLooks.of(context)) {
      case HoldCardLook.pour:
        final fill = color;
        return PointingPortal(
          shown: shown,
          side: side,
          ink: _Pour(moment, fill),
          card: _Poured(
            moment: moment,
            color: fill.readableOn(fill, contrast: 6),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.space4,
                vertical: context.spacing.space3,
              ),
              // The color behind the words changes, so theirs stays plain.
              child: _HoldWords(hold: hold, label: label),
            ),
          ),
          child: child,
        );
      case HoldCardLook.ring:
        return PointingPortal(
          shown: shown,
          side: side,
          card: Padding(
            padding: EdgeInsets.all(context.spacing.space3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space3,
              children: [
                _HoldRing(moment: moment, color: color, icon: icon),
                Flexible(
                  child: _HoldWords(hold: hold, label: label, color: color),
                ),
              ],
            ),
          ),
          child: child,
        );
    }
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
  const _HoldWords({required this.hold, required this.label, this.color});

  final ButtonHold hold;
  final String label;
  final Color? color;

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
          ButtonHold.ask(label),
          style: texts.titleSmall!.copyWith(
            color:
                color?.readableOn(colors.surfaceEmphasized) ??
                colors.contentPrimary,
          ),
        ),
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

/// The icon of the action in a ring that closes. A heavier button has a ring
/// of several pieces, which snap shut one by one.
class _HoldRing extends StatelessWidget {
  const _HoldRing({
    required this.moment,
    required this.color,
    required this.icon,
  });

  final _Moment moment;
  final Color color;
  final Widget? icon;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ink = color.readableOn(colors.surfaceEmphasized);
    final inked = ink.readableOn(ink, contrast: 6);
    return AnimatedBuilder(
      animation: moment.changes,
      builder: (context, _) {
        final still = moment.still || moment.acted;
        return Transform.translate(
          offset: Offset(
            still ? 0 : moment.weight.shake(moment.passed) * 0.8,
            0,
          ),
          child: Transform.scale(
            scale: still
                ? 1
                : 1 -
                      0.1 * moment.passed +
                      0.22 * moment.ringing * moment.ringing,
            child: CustomPaint(
              size: const Size.square(_size),
              painter: _RingPainter(
                locks: moment.weight.locks,
                filled: moment.filled,
                acted: moment.acted,
                color: ink,
                rail: colors.contentPrimary.withValues(alpha: 0.14),
              ),
              child: SizedBox.square(
                dimension: _size,
                child: IconTheme.merge(
                  data: IconThemeData(
                    size: 20,
                    color: moment.acted ? inked : ink,
                  ),
                  child: Center(
                    child: moment.acted
                        ? const Icon(Icons.check_rounded)
                        : icon ?? const Icon(Icons.touch_app_outlined),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

final class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.locks,
    required this.filled,
    required this.acted,
    required this.color,
    required this.rail,
  });

  final int locks;
  final double filled;
  final bool acted;
  final Color color;
  final Color rail;

  static const _thick = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final radius = size.width / 2 - _thick / 2;
    final gap = locks == 1 ? 0.0 : 0.34;
    final long = 2 * pi / locks - gap;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _thick;
    final ring = Rect.fromCircle(center: middle, radius: radius);
    for (var lock = 0; lock < locks; lock++) {
      final start = -pi / 2 + gap / 2 + lock * (long + gap);
      canvas.drawArc(ring, start, long, false, line..color = rail);
      final along = clampDouble(filled * locks - lock, 0, 1);
      if (along <= 0) continue;
      canvas.drawArc(ring, start, long * along, false, line..color = color);
    }
    canvas.drawCircle(
      middle,
      radius - _thick / 2 - 3,
      Paint()
        ..color = color.withValues(alpha: acted ? 1 : 0.14 + 0.22 * filled),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.filled != filled ||
      old.acted != acted ||
      old.color != color ||
      old.locks != locks;
}
