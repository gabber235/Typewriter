import "package:typewriter_panel/typewriter_panel.dart";

/// Something that plays once over the whole panel and starts at one place.
///
/// Two equal effects count as the same one.
@immutable
abstract class PanelEffect {
  const PanelEffect();

  Duration get takes;

  /// Paints over a panel of [size]. It starts at [from], and [way] goes evenly
  /// from 0 to 1. At both ends nothing may be left of it.
  void paint(Canvas canvas, Size size, Rect from, double way);
}

/// Plays a [PanelEffect] over [child].
///
/// The page below goes on as always: it gets every click and key, and is not
/// built or painted again for an effect. Without an effect nothing is there.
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
  ({PanelEffect effect, Rect from})? _playing;

  @override
  void initState() {
    super.initState();
    _way = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (!status.isAnimating) setState(() => _playing = null);
      });
  }

  void _play(PanelEffect effect, RenderBox place) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (_playing case final playing?) {
      unawaited(playing.effect == effect ? _way.forward() : _way.reverse());
      return;
    }
    // Going back to the start also tells that nothing plays.
    _way
      ..duration = effect.takes
      ..value = 0;
    setState(() {
      _playing = (
        effect: effect,
        from: MatrixUtils.transformRect(
          place.getTransformTo(context.findRenderObject()),
          Offset.zero & place.size,
        ),
      );
    });
    unawaited(_way.forward());
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_playing case (:final effect, :final from))
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: PlayingEffect(effect, from, _way)),
          ),
        ),
    ],
  );
}

/// The [effect] that [PanelEffects] plays now.
class PlayingEffect extends CustomPainter {
  const PlayingEffect(this.effect, this.from, this.way) : super(repaint: way);

  final PanelEffect effect;
  final Rect from;
  final Animation<double> way;

  @override
  void paint(Canvas canvas, Size size) =>
      effect.paint(canvas, size, from, way.value);

  @override
  bool shouldRepaint(PlayingEffect old) =>
      old.effect != effect || old.from != from || old.way != way;
}
