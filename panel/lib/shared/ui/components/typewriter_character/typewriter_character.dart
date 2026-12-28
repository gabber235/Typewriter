import "package:typewriter_panel/typewriter_panel.dart";

export "character_play.dart";
export "character_stage.dart";
export "typewriter_act.dart";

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
/// There is one typewriter in a place. When what shows it makes room for
/// something that shows it as well, it goes over to its place there and does
/// what is asked of it now.
///
/// It is as large as fits the box it gets, and keeps its place there while it
/// loads. A screen reader skips it, so what it shows must also be told in words.
class TypewriterCharacter extends ConsumerWidget {
  const TypewriterCharacter({
    this.doing = TypewriterAct.idle,
    this.comesFrom = const Offset(0, 0.14),
    super.key,
  });

  final TypewriterAct doing;

  /// Where it comes from and goes back to when there is no other one, in shares
  /// of its own size.
  final Offset comesFrom;

  /// The width of the drawing compared to its height.
  static const _aspectRatio = 700 / 640;

  /// How large it gets [within] a place, and no higher than [most].
  static Size within(Size place, {double most = double.infinity}) {
    final height = min(most, min(place.height, place.width / _aspectRatio));
    return Size(height * _aspectRatio, height);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = ref.watch(characterFileProvider).value;
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: _aspectRatio,
        child: file == null
            ? null
            : _Performer(
                file: file,
                doing: doing,
                comesFrom: comesFrom,
                stage: ref.watch(characterStageProvider),
              ),
      ),
    );
  }
}

class _Performer extends HookWidget {
  const _Performer({
    required this.file,
    required this.doing,
    required this.comesFrom,
    required this.stage,
  });

  final LottieComposition file;
  final TypewriterAct doing;
  final Offset comesFrom;
  final CharacterStage stage;

  /// Where its eyes are, as a part of its height.
  static const _eyes = 0.58;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final scope = LayerScope.coverOf(context);
    final leaving = scope?.leaving ?? false;
    final ticks = useSingleTickerProvider();
    final part = useMemoized(
      () =>
          CharacterPart(stage: stage, play: CharacterPlay(file), vsync: ticks),
      [file, stage],
    );
    useEffect(() => part.dispose, [part]);
    part.comesFrom = comesFrom;
    useEffect(() {
      part
        ..still = still
        ..act = doing;
      return null;
    }, [part, still, doing]);
    useEffect(() {
      Rect? place() => scope?.place;
      leaving ? part.leave(place) : part.arrive(place);
      return null;
    }, [part, leaving]);

    useEffect(() {
      if (still) return null;
      void follow(PointerEvent event) {
        final box = context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) return;
        part.play?.lookingAt = switch (event) {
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
    }, [part, still]);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () => part.play?.press(),
      child: RepaintBoundary(child: CharacterView(part)),
    );
  }

  /// Turns further the further away the pointer is, but never more than 1.
  static Offset _direction(Offset pointer, Size size) {
    final far = pointer / (size.shortestSide / 2);
    return far / sqrt(1 + far.distanceSquared);
  }
}
