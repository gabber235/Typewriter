part of "../story.dart";

/// The typewriter builds a small story in the editor next to it, and it happens
/// in a Minecraft world behind them. It shows what Typewriter does, over and
/// over.
///
/// The world has no edge, so this fills the page, and everything that matters is
/// inside [place]. A screen reader only gets the answers a person can give, so
/// what it shows must also be told in words.
class StoryStage extends HookConsumerWidget {
  const StoryStage({
    required this.place,
    required this.world,
    required this.words,
    this.doing,
    super.key,
  });

  /// Where the story is told.
  final Rect place;

  /// How far the world around it goes.
  final Rect world;

  /// On which side of it the words of the page are.
  final AxisDirection words;

  /// What the typewriter does instead of its part in the story, which goes on
  /// without it.
  final TypewriterAct? doing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = MediaQuery.disableAnimationsOf(context);
    final pixels = ref.watch(storyPixelsProvider).value;
    final ready =
        pixels != null && ref.watch(characterFileProvider).value != null;
    final clock = ref.watch(storyClockProvider);
    final tickers = useSingleTickerProvider();
    useEffect(() {
      if (still) clock.rest();
      return null;
    }, [clock, still]);
    useEffect(() {
      if (still || !ready) return null;
      var before = Duration.zero;
      // It waits by itself while the page is covered or the window is hidden.
      final ticker = SteadyTickers(tickers).createTicker((now) {
        ref.read(storyClockProvider).advance(now - before);
        before = now;
      });
      unawaited(ticker.start());
      return ticker.dispose;
    }, [still, ready]);

    final plan = _StoryPlan(place);
    final inside = plan.insideOf(world, words);
    final scenes = useMemoized(() => <Tale, Scene>{}, [pixels]);
    Scene sceneOf(Tale tale) => scenes[tale] ??= tale.scene(pixels!);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: AnimatedOpacity(
            opacity: pixels == null ? 0 : 1,
            duration: const Duration(milliseconds: 500),
            child: pixels == null
                ? const SizedBox.expand()
                : StoryWorld(
                    pixels: pixels,
                    sceneOf: sceneOf,
                    clock: clock,
                    stage: plan.stage,
                    inside: inside,
                    world: world,
                    words: words,
                  ),
          ),
        ),
        if (ready) ...[
          ExcludeSemantics(
            child: _WorldWords(
              sceneOf: sceneOf,
              clock: clock,
              stage: plan.stage,
              inside: inside,
            ),
          ),
          _Answers(clock: clock, stage: plan.stage),
        ],
        if (plan.card case final card? when ready)
          Positioned.fromRect(
            rect: card,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: FittedBox(child: _EditorCard(clock: clock)),
              ),
            ),
          ),
        Positioned.fromRect(
          rect: plan.typewriter,
          child: ValueListenableBuilder(
            valueListenable: clock.moment,
            builder: (context, moment, _) =>
                // Another clock is somewhere else in the story, and it with it.
                TypewriterCharacter(
                  key: ObjectKey(clock),
                  doing: doing ?? moment.doing,
                  doneFor: doing == null ? clock.doingFor : null,
                ),
          ),
        ),
      ],
    );
  }
}

/// Where everything of the story is in the place it gets: the world, and below
/// it the typewriter with the editor to its right.
class _StoryPlan {
  factory _StoryPlan(Rect place) {
    const card = _EditorCard.size;
    // How high the typewriter is, next to the card if that can be read.
    final high = (place.height * 0.3).clamp(_leastHigh, 216.0);
    final beside = TypewriterCharacter.within(
      Size(
        (place.width - (card.width + _EditorCard.sticksOut) * _leastScale) /
            1.1,
        high,
      ),
    );
    final reads = beside.height >= _leastHigh;
    final wide = reads
        ? beside
        : TypewriterCharacter.within(Size(place.width, high));
    final gap = wide.width * 0.1;
    const across = _EditorCard.sticksOut;
    final scale = min(
      1.18,
      min(
        (place.width - wide.width - gap) / (card.width + across),
        max(high / card.height, _leastScale),
      ),
    );
    final whole =
        wide.width + (reads ? gap + (card.width + across) * scale : 0);
    final left = place.left + (place.width - whole) / 2;
    final typewriter = Rect.fromLTWH(
      left,
      place.bottom - wide.height,
      wide.width,
      wide.height,
    );
    return _StoryPlan._(
      stage: Rect.fromLTRB(
        place.left,
        place.top,
        place.right,
        place.bottom - wide.height * 0.78,
      ),
      typewriter: typewriter,
      card: reads
          ? Rect.fromLTWH(
              typewriter.right + gap,
              min(
                typewriter.center.dy - card.height * scale * 0.42,
                place.bottom - card.height * scale,
              ),
              card.width * scale,
              card.height * scale,
            )
          : null,
    );
  }

  const _StoryPlan._({
    required this.stage,
    required this.typewriter,
    required this.card,
  });

  static const _leastHigh = 84.0;

  /// Smaller than this the card cannot be read, and is left out.
  static const _leastScale = 0.76;

  final Rect stage;
  final Rect typewriter;
  final Rect? card;

  /// The part of the picture that nothing covers, with some room to its edges.
  /// The world melts away towards the words, and the typewriter and its card
  /// stand before it.
  Rect insideOf(Rect world, AxisDirection words) {
    final whole = _Melt(stage: stage, world: world, words: words).whole;
    final low = min(typewriter.top, card?.top ?? double.infinity);
    return Rect.fromLTRB(
      max(stage.left, whole.left),
      // Here are the bands of a cutscene.
      stage.top + stage.height * 0.03,
      min(stage.right, whole.right),
      min(low, min(whole.bottom, stage.bottom - stage.height * 0.045)),
    ).deflate((stage.shortestSide * _room).clamp(8, 44));
  }

  static const _room = 0.055;
}
