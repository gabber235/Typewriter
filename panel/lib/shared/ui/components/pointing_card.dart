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
    this.look = const PointingCardLook(),
    super.key,
  });

  /// Where it lies, which its layout tells.
  final CardPlace place;
  final Animation<double> arrival;
  final PointingCardLook look;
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
          fill: look.fill ?? colors.surfaceEmphasized,
          side: look.side,
          radius: look.radius ?? context.shapes.largeBorderRadius,
          shadow: colors.shadow.withValues(alpha: 0.4),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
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

/// Where a [PointingCard] lies beside its target: above it, or below without
/// room there, and always inside the window.
final class CardPlace {
  static const _gap = 12.0;
  static const _edge = 12.0;
  static const widest = 340.0;

  Size _size = Size.zero;
  double _arrow = 0;
  bool _above = true;

  /// The point of the card nearest to its target.
  Alignment get anchor => Alignment(
    _size.width == 0 ? 0 : _arrow / _size.width * 2 - 1,
    _above ? 1 : -1,
  );

  /// Places a card of [size] in a window of [window] and returns its corner.
  Offset beside(
    Rect target, {
    required Size size,
    required Size window,
    bool below = false,
  }) {
    final need = size.height + _gap + _edge;
    final roomAbove = target.top >= need;
    final roomBelow = window.height - target.bottom >= need;
    _above = below ? !roomBelow && roomAbove : roomAbove || !roomBelow;
    _size = size;
    final left = clampDouble(
      target.center.dx - size.width / 2,
      _edge,
      max(_edge, window.width - size.width - _edge),
    );
    _arrow = clampDouble(target.center.dx - left, 18, max(18, size.width - 18));
    return Offset(
      left,
      _above ? target.top - _gap - size.height : target.bottom + _gap,
    );
  }
}

/// Puts a [PointingCard] at the child of an [OverlayPortal].
class PointingCardLayer extends HookWidget {
  const PointingCardLayer({
    required this.layout,
    required this.arrival,
    required this.child,
    super.key,
  });

  /// Where the child is, as its [OverlayPortal] tells.
  final OverlayChildLayoutInfo layout;
  final Animation<double> arrival;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final place = useMemoized(CardPlace.new);
    return CustomSingleChildLayout(
      delegate: _Beside(
        place,
        MatrixUtils.transformRect(
          layout.childPaintTransform,
          Offset.zero & layout.childSize,
        ),
      ),
      child: PointingCard(place: place, arrival: arrival, child: child),
    );
  }
}

/// Shows [card] at [child] for as long as [shown], until another card comes.
class PointingPortal extends HookWidget {
  const PointingPortal({
    required this.shown,
    required this.card,
    required this.child,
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
            layout: layout,
            arrival: arrival,
            child: card,
          ),
        ),
      ),
      child: child,
    );
  }
}

final class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.place, this.target);

  final CardPlace place;
  final Rect target;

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
      place.beside(target, size: childSize, window: size);

  @override
  bool shouldRelayout(_Beside old) =>
      old.target != target || old.place != place;
}

final class _CardPainter extends CustomPainter {
  const _CardPainter({
    required this.place,
    required Animation<double> arrival,
    required this.fill,
    required this.side,
    required this.radius,
    required this.shadow,
  }) : super(repaint: arrival);

  static const _arrow = 12.0;

  /// Read while it paints, since the layout decides it.
  final CardPlace place;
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
    final turn = Matrix4.identity()
      ..translateByDouble(
        place._arrow,
        place._above ? size.height - 1 : 1,
        0,
        1,
      )
      ..rotateZ(pi / 4);
    final shape = Path.combine(
      PathOperation.union,
      Path()..addRRect(radius.toRRect(Offset.zero & size).scaleRadii()),
      tip.transform(turn.storage),
    );
    canvas
      ..drawPath(
        shape.shift(const Offset(0, 8)),
        Paint()
          ..color = shadow
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            Shadow.convertRadiusToSigma(24),
          ),
      )
      ..drawPath(shape, Paint()..color = fill);
    if (side case final side? when side.style != BorderStyle.none) {
      canvas.drawPath(shape, side.toPaint());
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) => true;
}
