import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// Something that plays once over the whole panel and starts at one place.
///
/// Two equal effects count as the same one.
@immutable
abstract class PanelEffect {
  const PanelEffect();

  Duration get takes;

  /// Paints a panel of [size], which looks like [page] right now. It starts at
  /// [from], and [way] goes evenly from 0 to 1. At both ends the page looks as it
  /// is.
  void paint(Canvas canvas, Size size, ui.Image page, Rect from, double way);
}

/// Plays a [PanelEffect] over [child].
///
/// The page goes on as always: it moves, gets every click and key, and is not
/// built again for an effect. Without an effect it is painted as ever.
class PanelEffects extends StatefulWidget {
  const PanelEffects({required this.child, super.key});

  final Widget child;

  /// Plays [effect] out of the place of [context].
  ///
  /// Another effect that still plays turns around instead and goes back to
  /// where it came from, so nothing jumps. A person who wants less motion sees
  /// nothing.
  static void play(BuildContext context, PanelEffect effect) => context
      .findAncestorStateOfType<_PanelEffectsState>()
      ?._play(effect, context.findRenderObject()! as RenderBox);

  @override
  State<PanelEffects> createState() => _PanelEffectsState();
}

class _PanelEffectsState extends State<PanelEffects>
    with SingleTickerProviderStateMixin {
  late final AnimationController _way;
  final _pictures = SnapshotController();
  final _painter = PlayingEffect._();

  @override
  void initState() {
    super.initState();
    _way = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status.isAnimating) return;
        _painter._playing = null;
        _pictures.allowSnapshotting = false;
      })
      ..addListener(() {
        if (!_way.isAnimating) return;
        _painter._way = _way.value;
        // The page moves meanwhile, so each frame needs a picture of its own.
        _pictures.clear();
      });
  }

  void _play(PanelEffect effect, RenderBox place) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (_painter._playing case final playing?) {
      unawaited(playing.effect == effect ? _way.forward() : _way.reverse());
      return;
    }
    // Going back to the start also tells that nothing plays.
    _way
      ..duration = effect.takes
      ..value = 0;
    _painter
      .._way = 0
      .._playing = (
        effect: effect,
        from: MatrixUtils.transformRect(
          place.getTransformTo(context.findRenderObject()),
          Offset.zero & place.size,
        ),
      );
    _pictures.allowSnapshotting = true;
    unawaited(_way.forward());
  }

  @override
  void dispose() {
    _way.dispose();
    _pictures.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _pictures,
    painter: _painter,
    // A page with something of the system in it, such as a web page, has no
    // picture. It stays as it is.
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: widget.child,
  );
}

/// Paints the effect that [PanelEffects] plays, if any.
class PlayingEffect extends SnapshotPainter {
  PlayingEffect._();

  ({PanelEffect effect, Rect from})? _playing;
  double _way = 0;

  /// What plays now.
  PanelEffect? get effect => _playing?.effect;

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) => painter(context, offset);

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawImageRect(
        image,
        Offset.zero & sourceSize,
        Offset.zero & size,
        Paint(),
      );
    if (_playing case (:final effect, :final from)) {
      effect.paint(canvas, size, image, from, _way);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PlayingEffect old) => old != this;
}
