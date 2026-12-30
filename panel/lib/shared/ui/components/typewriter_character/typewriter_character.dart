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
class TypewriterCharacter extends HookConsumerWidget {
  const TypewriterCharacter({
    this.doing = TypewriterAct.idle,
    this.comesFrom = const Offset(0, 0.14),
    this.page,
    this.doneFor,
    super.key,
  });

  final TypewriterAct doing;

  /// How many seconds it does that already when it comes, for a place that
  /// opens in the middle of something. Without it, it goes on from where the one
  /// was that it takes the place of.
  final double? doneFor;

  /// Where it comes from and goes back to when there is no other one, in shares
  /// of its own size.
  final Offset comesFrom;

  /// A page of your own in its roller, instead of its small one with lines. It
  /// is as wide as the roller, as high as it wants to be, and it moves up when it
  /// comes and down when it goes. One with another key only comes up once this
  /// one is down.
  final Widget? page;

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
    final roller = _useRoller(page);
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: _aspectRatio,
        child: file == null
            ? null
            : _Performer(
                file: file,
                doing: doing,
                doneFor: doneFor,
                comesFrom: comesFrom,
                page: switch (roller.page) {
                  final page? => _RollerPage(up: roller.up, child: page),
                  null => null,
                },
                stage: ref.watch(characterStageProvider),
              ),
      ),
    );
  }
}

/// The page that is in the roller now, and how far it is up. [next] takes its
/// place once it is down, since there is room for one.
({Widget? page, Animation<double> up}) _useRoller(Widget? next) {
  final still = MediaQuery.disableAnimationsOf(useContext());
  final up = useAnimationController(
    duration: const Duration(milliseconds: 460),
    reverseDuration: const Duration(milliseconds: 260),
    initialValue: 1,
  );
  final page = useRef(next);
  final turned = useState(0);
  final waiting = useRef(next)..value = next;
  final same =
      still ||
      switch ((page.value, next)) {
        (final now?, final next?) => Widget.canUpdate(now, next),
        (final now, final next) => now == next,
      };
  // The same page only shows what is new on it.
  if (same) page.value = next;
  useEffect(() {
    if (same) {
      unawaited(up.forward());
      return null;
    }
    void turn() {
      page.value = waiting.value;
      turned.value++;
    }

    if (page.value == null) {
      turn();
      unawaited(up.forward(from: 0));
      return null;
    }
    void down(AnimationStatus status) {
      if (status.isDismissed) turn();
    }

    up.addStatusListener(down);
    unawaited(up.reverse());
    return () => up.removeStatusListener(down);
  }, [same, turned.value]);
  return (page: page.value, up: up);
}

/// The place behind the roller that a page comes out of.
class _RollerPage extends StatelessWidget {
  const _RollerPage({required this.up, required this.child});

  final Animation<double> up;
  final Widget child;

  static final _slides = Tween(
    begin: const Offset(0, 1),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Where the roller is in the drawing.
      final scale = constraints.maxWidth / 700;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 204 * scale,
            width: 292 * scale,
            bottom: constraints.maxHeight - 326 * scale,
            child: ClipRect(
              child: Slide(position: up.drive(_slides), child: child),
            ),
          ),
        ],
      );
    },
  );
}

/// Keeps [child] in the roller while the typewriter jumps, leans and breathes.
class _WithRoller extends StatelessWidget {
  const _WithRoller({required this.part, required this.child});

  final CharacterPart part;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final scale = place.maxWidth / 700;
      return AnimatedBuilder(
        animation: part,
        child: child,
        builder: (context, child) => Transform(
          transform: Matrix4.diagonal3Values(scale, scale, 1)
            ..multiply(part.play?.rollerMoved ?? Matrix4.identity())
            ..multiply(Matrix4.diagonal3Values(1 / scale, 1 / scale, 1)),
          child: child,
        ),
      );
    },
  );
}

class _Performer extends HookWidget {
  const _Performer({
    required this.file,
    required this.doing,
    required this.doneFor,
    required this.comesFrom,
    required this.page,
    required this.stage,
  });

  final LottieComposition file;
  final TypewriterAct doing;
  final double? doneFor;
  final Offset comesFrom;

  /// The page in its roller, or null while it has its own small one.
  final Widget? page;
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
      if (doneFor case final since?) part.actSince(doing, since);
      return null;
    }, [part]);
    useEffect(() {
      part
        ..ownPage = page == null
        ..still = still
        ..act = doing;
      return null;
    }, [part, still, doing, page == null]);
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

    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (page case final page?) _WithRoller(part: part, child: page),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => part.play?.press(),
          child: RepaintBoundary(child: CharacterView(part)),
        ),
      ],
    );
  }

  /// Turns further the further away the pointer is, but never more than 1.
  static Offset _direction(Offset pointer, Size size) {
    final far = pointer / (size.shortestSide / 2);
    return far / sqrt(1 + far.distanceSquared);
  }
}
