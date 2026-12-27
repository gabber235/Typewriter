import "package:typewriter_panel/typewriter_panel.dart";

export "character_play.dart";

part "typewriter_character.g.dart";

/// The drawing of the character with all its parts, read once for the whole
/// panel. `tools/typewriter_character` makes the file.
@Riverpod(keepAlive: true)
Future<LottieComposition> characterFile(Ref ref) async =>
    LottieComposition.fromByteData(
      await rootBundle.load("assets/typewriter_character.json"),
    );

/// The typewriter that lives in the panel. It shows what [doing] says, looks at
/// the pointer and hops when it is pressed.
///
/// It is as large as fits the box it gets, and keeps its place there while it
/// loads. A screen reader skips it, so what it shows must also be told in words.
class TypewriterCharacter extends ConsumerWidget {
  const TypewriterCharacter({this.doing = TypewriterAct.idle, super.key});

  final TypewriterAct doing;

  /// The width of the drawing compared to its height.
  static const _aspectRatio = 700 / 640;

  /// How large it gets [within] a place, and no higher than [most].
  static Size within(Size place, {double most = double.infinity}) {
    final height = min(most, min(place.height, place.width / _aspectRatio));
    return Size(height * _aspectRatio, height);
  }

  static const _appears = Duration(milliseconds: 240);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = ref.watch(characterFileProvider).value;
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: _aspectRatio,
        child: AnimatedOpacity(
          opacity: file == null ? 0 : 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : _appears,
          child: file == null ? null : _Performer(file: file, doing: doing),
        ),
      ),
    );
  }
}

class _Performer extends HookWidget {
  const _Performer({required this.file, required this.doing});

  final LottieComposition file;
  final TypewriterAct doing;

  /// Where its eyes are, as a part of its height.
  static const _eyes = 0.58;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final play = useMemoized(() => CharacterPlay(file), [file]);
    useEffect(() => play.dispose, [play]);
    useEffect(() {
      play
        ..still = still
        ..perform(doing);
      return null;
    }, [play, still, doing]);

    final latest = useRef(play)..value = play;
    final ticks = useSingleTickerProvider();
    final clock = useMemoized(() {
      var before = Duration.zero;
      return ticks.createTicker((now) {
        // It starts at zero again after it stopped.
        latest.value.advance(now < before ? now : now - before);
        before = now;
      });
    });
    useEffect(() => clock.dispose, const []);
    useEffect(() {
      if (still) return null;
      unawaited(clock.start());
      return clock.stop;
    }, [still]);

    useEffect(() {
      if (still) return null;
      void follow(PointerEvent event) {
        final box = context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) return;
        play.lookingAt = switch (event) {
          PointerRemovedEvent() ||
          PointerCancelEvent() ||
          PointerUpEvent(kind: PointerDeviceKind.touch) => Offset.zero,
          _ => _direction(
            box.globalToLocal(event.position) -
                Offset(box.size.width / 2, box.size.height * _eyes),
            box.size,
          ),
        };
      }

      // Over the whole window, also where something else takes the pointer.
      final pointers = GestureBinding.instance.pointerRouter
        ..addGlobalRoute(follow);
      return () => pointers.removeGlobalRoute(follow);
    }, [play, still]);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: play.press,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          isComplex: true,
          painter: _CharacterPainter(play),
        ),
      ),
    );
  }

  /// Turns further the further away the pointer is, but never more than 1.
  static Offset _direction(Offset pointer, Size size) {
    final far = pointer / (size.shortestSide / 2);
    return far / sqrt(1 + far.distanceSquared);
  }
}

class _CharacterPainter extends CustomPainter {
  _CharacterPainter(this.play) : super(repaint: play);

  final CharacterPlay play;

  @override
  void paint(Canvas canvas, Size size) => play.draw(canvas, size);

  @override
  bool shouldRepaint(_CharacterPainter oldDelegate) => oldDelegate.play != play;
}
