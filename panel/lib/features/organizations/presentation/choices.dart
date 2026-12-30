part of "route.dart";

/// One of the two ways into another organization: the card it opens, and what
/// opens and closes that.
final class _Choice {
  const _Choice(this.popup, this.card, {this.locked = false});

  final AnchoredPopupController popup;
  final Widget card;

  /// Whether the card only tells why it is not possible yet.
  final bool locked;
}

/// Opens the card of [choice] out of [trigger], or in a sheet on a phone.
class _OpensCard extends StatelessWidget {
  const _OpensCard({required this.choice, required this.trigger});

  final _Choice choice;
  final Widget trigger;

  static const _width = 340.0;

  @override
  Widget build(BuildContext context) => SheetOnPhone(
    controller: choice.popup,
    content: (context, _) => _padded(context),
    trigger: trigger,
    popup: AnchoredPopup(
      controller: choice.popup,
      previews: false,
      targetAnchor: Alignment.bottomCenter,
      popupAnchor: Alignment.topCenter,
      offset: Offset(0, context.spacing.space2),
      maxWidth: _width,
      maxHeight: 580,
      builder: (context, _) => trigger,
      popupBuilder: (context, _) =>
          SizedBox(width: _width, child: _padded(context)),
    ),
  );

  Widget _padded(BuildContext context) => SingleChildScrollView(
    primary: false,
    padding: EdgeInsets.all(context.spacing.space4),
    child: choice.card,
  );
}

/// Puts [child] on the faint dots the cards lie on.
class _Dotted extends StatelessWidget {
  const _Dotted({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DotsPainter(
      context.colors.contentPrimary.withValues(alpha: 0.17),
    ),
    child: child,
  );
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter(this.color);

  final Color color;

  static const _step = 22.0;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPoints(
    ui.PointMode.points,
    [
      for (var y = _step / 2; y < size.height; y += _step)
        for (var x = _step / 2; x < size.width; x += _step) Offset(x, y),
    ],
    Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round,
  );

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

/// Holds the keyboard when the page opens, so its keys work at once. Nothing is
/// lit up for it.
///
/// It takes no height and stands over the beginning of what comes below, so the
/// first arrow down goes to the first thing there.
class _ReadingStart extends StatelessWidget {
  const _ReadingStart({this.focusNode});

  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    heightFactor: 1,
    child: Focus(
      focusNode: focusNode,
      autofocus: true,
      skipTraversal: true,
      child: SizedBox(width: context.spacing.space12),
    ),
  );
}
