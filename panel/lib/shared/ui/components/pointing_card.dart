import "package:typewriter_panel/typewriter_panel.dart";

/// The card that is on screen. Of the cards that come by themselves there is
/// one at a time.
final cardOnScreen = ValueNotifier<Object?>(null);

/// A card that points at the thing it says something about.
///
/// Every tooltip and every message at a control is one of these.
class PointingCard extends StatelessWidget {
  const PointingCard({
    required this.place,
    required this.arrival,
    required this.child,
    this.ink,
    this.look = const PointingCardLook(),
    super.key,
  });

  /// Where it lies, which its layout tells.
  final CardPlace place;
  final Animation<double> arrival;
  final PointingCardLook look;

  /// What moves on the card behind [child].
  final CardInk? ink;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedBuilder(
      animation: arrival,
      builder: (context, child) => Opacity(
        opacity: clampDouble(arrival.value, 0, 1),
        child: Transform.scale(
          // It grows out of what it points at.
          alignment: place.anchor,
          scale: 0.9 + 0.1 * Curves.easeOutBack.transform(arrival.value),
          child: child,
        ),
      ),
      child: CustomPaint(
        painter: _CardPainter(
          place: place,
          arrival: arrival,
          ink: ink,
          fill: look.fill ?? colors.surfaceEmphasized,
          side: look.side,
          radius: look.radius ?? context.shapes.largeBorderRadius,
          shadow: colors.shadow.withValues(
            alpha: context.isDarkMode ? 0.24 : 0.1,
          ),
        ),
        child: _Placed(
          place: place,
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}

/// Paints on a [PointingCard], in its shape and with its tip, so that a card can
/// show something happening at what it points at.
abstract class CardInk {
  const CardInk(this.repaint);

  final Listenable repaint;

  /// How much larger than its words the card is now. The words keep still.
  double get swell => 0;

  /// Paints on a card of [size] that points at its target with [tip].
  void paint(Canvas canvas, Size size, Offset tip);

  /// Whether [other] paints the same.
  bool isSame(CardInk other);
}

class _Placed extends InheritedWidget {
  const _Placed({required this.place, required super.child});

  final CardPlace place;

  @override
  bool updateShouldNotify(_Placed old) => old.place != place;
}

/// How a [PointingCard] may differ where a creator asks for it.
@immutable
final class PointingCardLook {
  const PointingCardLook({this.fill, this.side, this.radius});

  final Color? fill;
  final BorderSide? side;
  final BorderRadius? radius;
}

/// How a [PointingCard] comes and goes.
AnimationController usePointingCardArrival() =>
    useAnimationController(duration: cardComes, reverseDuration: cardGoes);

const cardComes = Duration(milliseconds: 180);
const cardGoes = Duration(milliseconds: 90);

/// How long a person points at something before its card comes. A card that
/// comes sooner would flash as the pointer passes.
const cardAfter = Duration(milliseconds: 350);

/// Where a [PointingCard] should lie, when there is room.
enum CardSide {
  above,
  below,

  /// To the right, or to the left. For a target among others above and below
  /// it, which the card may not cover.
  aside,
}

/// Where a [PointingCard] lies beside its target. It goes to the other side
/// without room where it should be, and is always inside the window.
final class CardPlace {
  static const _gap = 12.0;
  static const _edge = 12.0;
  static const widest = 340.0;

  /// Where the card around [context] lies.
  static CardPlace of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Placed>()!.place;

  Size _size = Size.zero;

  /// How far along its edge the card points, and where it lies.
  double _arrow = 0;
  AxisDirection _to = AxisDirection.up;

  /// The point of the card nearest to its target.
  Alignment get anchor {
    double along(double length) => length == 0 ? 0 : _arrow / length * 2 - 1;
    return switch (_to) {
      AxisDirection.up => Alignment(along(_size.width), 1),
      AxisDirection.down => Alignment(along(_size.width), -1),
      AxisDirection.right => Alignment(-1, along(_size.height)),
      AxisDirection.left => Alignment(1, along(_size.height)),
    };
  }

  /// Where a card of [size] touches what it points at.
  Offset tip(Size size) => _onEdge(size, 7);

  /// The point of its edge nearest to the target, moved [out] of the card.
  Offset _onEdge(Size size, double out) => switch (_to) {
    AxisDirection.up => Offset(_arrow, size.height + out),
    AxisDirection.down => Offset(_arrow, -out),
    AxisDirection.right => Offset(-out, _arrow),
    AxisDirection.left => Offset(size.width + out, _arrow),
  };

  /// Places a card of [size] in a window of [window] and returns its corner.
  Offset beside(
    Rect target, {
    required Size size,
    required Size window,
    CardSide side = CardSide.above,
  }) {
    final tall = size.height + _gap + _edge;
    final wide = size.width + _gap + _edge;
    final roomAbove = target.top >= tall;
    final roomBelow = window.height - target.bottom >= tall;
    _size = size;
    _to = switch (side) {
      CardSide.aside when window.width - target.right >= wide =>
        AxisDirection.right,
      CardSide.aside when target.left >= wide => AxisDirection.left,
      CardSide.below when roomBelow || !roomAbove => AxisDirection.down,
      CardSide.below => AxisDirection.up,
      _ when roomAbove || !roomBelow => AxisDirection.up,
      _ => AxisDirection.down,
    };

    /// Centers the card on the target along one edge, and points at it.
    double slide(double center, double length, double room) {
      final start = clampDouble(
        center - length / 2,
        _edge,
        max(_edge, room - length - _edge),
      );
      _arrow = clampDouble(center - start, 18, max(18, length - 18));
      return start;
    }

    double across() => slide(target.center.dx, size.width, window.width);
    double down() => slide(target.center.dy, size.height, window.height);
    return switch (_to) {
      AxisDirection.up => Offset(across(), target.top - _gap - size.height),
      AxisDirection.down => Offset(across(), target.bottom + _gap),
      AxisDirection.right => Offset(target.right + _gap, down()),
      AxisDirection.left => Offset(target.left - _gap - size.width, down()),
    };
  }
}

/// Where the child of an [OverlayPortal] is.
extension OverlayTarget on OverlayChildLayoutInfo {
  Rect get target =>
      MatrixUtils.transformRect(childPaintTransform, Offset.zero & childSize);
}

/// Puts a [PointingCard] at a [target].
class PointingCardLayer extends HookWidget {
  const PointingCardLayer({
    required this.target,
    required this.arrival,
    required this.child,
    this.ink,
    this.side = CardSide.above,
    super.key,
  });

  /// Where the thing it points at is, in the space this layer covers.
  final Rect target;
  final Animation<double> arrival;
  final CardInk? ink;
  final CardSide side;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final place = useMemoized(CardPlace.new);
    return CustomSingleChildLayout(
      delegate: _Beside(place, target, side),
      child: PointingCard(
        place: place,
        arrival: arrival,
        ink: ink,
        child: child,
      ),
    );
  }
}

/// Shows [card] at [child] for as long as [shown], until another card comes.
class PointingPortal extends HookWidget {
  const PointingPortal({
    required this.shown,
    required this.card,
    required this.child,
    this.ink,
    this.side = CardSide.above,
    this.part,
    super.key,
  });

  /// When the last card went away, by itself or for another.
  static DateTime _left = DateTime.fromMillisecondsSinceEpoch(0);

  /// How long to wait for the next card. A person who goes from one to the next
  /// reads them all.
  static Duration get delay =>
      cardOnScreen.value != null ||
          clock.now().difference(_left) < const Duration(milliseconds: 300)
      ? Duration.zero
      : cardAfter;

  final bool shown;
  final CardSide side;

  /// The part of [child] it points at, or null for all of it.
  final Rect? part;
  final CardInk? ink;
  final Widget card;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final portal = useMemoized(OverlayPortalController.new);
    final self = useMemoized(Object.new);
    final arrival = usePointingCardArrival();
    useEffect(() {
      void follow() {
        if (cardOnScreen.value == self || !portal.isShowing) return;
        _left = clock.now();
        arrival.reverse().whenComplete(() {
          if (context.mounted && arrival.isDismissed) portal.hide();
        });
      }

      cardOnScreen.addListener(follow);
      return () {
        cardOnScreen.removeListener(follow);
        if (cardOnScreen.value == self) cardOnScreen.value = null;
      };
    }, const []);
    useEffect(() {
      // Showing a portal rebuilds the overlay, which may not happen mid build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (shown) {
          RawTooltip.dismissAllToolTips();
          cardOnScreen.value = self;
          portal.show();
          arrival.forward();
        } else if (cardOnScreen.value == self) {
          cardOnScreen.value = null;
        }
      });
      return null;
    }, [shown]);

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: portal,
      overlayChildBuilder: (context, layout) => IgnorePointer(
        // What it points at tells a screen reader the same.
        child: ExcludeSemantics(
          child: PointingCardLayer(
            target: switch (part) {
              final part? => MatrixUtils.transformRect(
                layout.childPaintTransform,
                part,
              ),
              null => layout.target,
            },
            arrival: arrival,
            side: side,
            ink: ink,
            child: OutsidePlate(child: card),
          ),
        ),
      ),
      child: child,
    );
  }
}

final class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.place, this.target, this.side);

  final CardPlace place;
  final Rect target;
  final CardSide side;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: min(
          CardPlace.widest,
          constraints.maxWidth - CardPlace._edge * 2,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      place.beside(target, size: childSize, window: size, side: side);

  @override
  bool shouldRelayout(_Beside old) =>
      old.target != target || old.side != side || old.place != place;
}

final class _CardPainter extends CustomPainter {
  _CardPainter({
    required this.place,
    required Animation<double> arrival,
    required this.ink,
    required this.fill,
    required this.side,
    required this.radius,
    required this.shadow,
  }) : super(repaint: Listenable.merge([arrival, ink?.repaint]));

  static const _arrow = 12.0;

  /// Read while it paints, since the layout decides it.
  final CardPlace place;
  final CardInk? ink;
  final Color fill;
  final BorderSide? side;
  final BorderRadius radius;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final tip = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: _arrow, height: _arrow),
          const Radius.circular(2.5),
        ),
      );
    final swell = ink?.swell ?? 0;
    final at = place._onEdge(size, swell - 1);
    final turn = Matrix4.identity()
      ..translateByDouble(at.dx, at.dy, 0, 1)
      ..rotateZ(pi / 4);
    final shape = Path.combine(
      PathOperation.union,
      Path()..addRRect(
        radius.toRRect(Offset.zero & size).inflate(swell).scaleRadii(),
      ),
      tip.transform(turn.storage),
    );
    canvas
      ..drawPath(
        shape.shift(const Offset(0, 2)),
        Paint()
          ..color = shadow
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            Shadow.convertRadiusToSigma(8),
          ),
      )
      ..drawPath(shape, Paint()..color = fill);
    if (ink case final ink?) {
      canvas
        ..save()
        ..clipPath(shape);
      ink.paint(canvas, size, place.tip(size));
      canvas.restore();
    }
    if (side case final side? when side.style != BorderStyle.none) {
      canvas.drawPath(shape, side.toPaint());
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) => true;
}

/// Whether something was [near] long enough to show its card. Set it to false
/// to put the card away before that ends.
ValueNotifier<bool> useLingers({required bool near}) {
  final lingers = useState(false);
  useEffect(() {
    if (!near) {
      lingers.value = false;
      return null;
    }
    // The delay changes with the cards on screen, so it is read only once.
    final linger = Timer(PointingPortal.delay, () => lingers.value = true);
    return linger.cancel;
  }, [near]);
  return lingers;
}
