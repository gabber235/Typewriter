import "package:typewriter_panel/typewriter_panel.dart";

part "story_colors.dart";
part "story_game_view.dart";
part "story_page_view.dart";

/// The typewriter writes a small story, and it happens in a Minecraft world
/// above it. It shows what Typewriter does, over and over.
///
/// While the typewriter is [doing] something else the story waits. A screen
/// reader skips all of it, so what it shows must also be told in words.
class StoryStage extends HookConsumerWidget {
  const StoryStage({this.doing, super.key});

  /// What the typewriter does instead of telling the story.
  final TypewriterAct? doing;

  /// How wide the typewriter is next to the game. On a small screen it takes
  /// more of it, so the page stays readable.
  static double _share(double width) => width < 480 ? 0.92 : 0.72;

  /// The height of the typewriter compared to its width.
  static const _typewriter = 640 / 700;

  /// How much of its own width the typewriter stands over the game.
  static const _overlaps = 0.24;

  /// How wide the game is [within] a place.
  static double _gameWidth(Size within) {
    double fits(double share) => min(
      within.width,
      within.height /
          (1 / StoryWorldPainter.aspectRatio +
              share * (_typewriter - _overlaps)),
    );
    final wide = fits(_share(within.width));
    return wide < 480 ? fits(_share(wide)) : wide;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = MediaQuery.disableAnimationsOf(context);
    final world = ref.watch(storyWorldFileProvider).value;
    final ready =
        world != null && ref.watch(characterFileProvider).value != null;
    final clock = ref.watch(storyClockProvider);
    final held = useRef(false)..value = doing != null;
    final tickers = useSingleTickerProvider();
    useEffect(() {
      if (still) {
        clock.rest();
        return null;
      }
      if (!ready) return null;
      var before = Duration.zero;
      // It waits by itself while the page is covered or the window is hidden.
      final ticker = SteadyTickers(tickers).createTicker((now) {
        clock.advance(now - before, held: held.value);
        before = now;
      });
      unawaited(ticker.start());
      return ticker.dispose;
    }, [clock, still, ready]);

    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final game = _gameWidth(constraints.biggest);
          final typewriter = game * _share(game);
          return Center(
            heightFactor: 1,
            child: SizedBox(
              width: game,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    heightFactor:
                        1 -
                        typewriter *
                            _overlaps /
                            (game / StoryWorldPainter.aspectRatio),
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: game,
                      height: game / StoryWorldPainter.aspectRatio,
                      child: _StoryGame(clock: clock, world: world),
                    ),
                  ),
                  SizedBox(
                    width: typewriter,
                    child: _Teller(clock: clock, doing: doing),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The typewriter, which types while the story does.
class _Teller extends StatelessWidget {
  const _Teller({required this.clock, required this.doing});

  final StoryClock clock;
  final TypewriterAct? doing;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: clock.moment,
    builder: (context, moment, _) => TypewriterCharacter(
      doing:
          doing ?? (moment.typing ? TypewriterAct.writing : TypewriterAct.idle),
      page: doing == null ? _StoryPaper(clock: clock) : null,
    ),
  );
}
