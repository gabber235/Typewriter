part of "../story.dart";

/// Text that comes letter by letter. Every letter has its place from the start,
/// so nothing moves while it is typed.
class _Written extends StatelessWidget {
  const _Written(this.text, {required this.letters, required this.style});

  final String text;
  final int letters;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final typed = letters.clamp(0, text.length);
    return Text.rich(
      TextSpan(
        text: text.substring(0, typed),
        children: [
          TextSpan(
            text: text.substring(typed),
            style: style.copyWith(color: StoryColors.unseen, shadows: const []),
          ),
        ],
      ),
      style: style,
      textScaler: TextScaler.noScaling,
    );
  }
}

/// Puts its child above a [point], as far as the place allows. The [tail] is
/// where along its width the child points down.
class _Above extends SingleChildLayoutDelegate {
  const _Above(this.point, {required this.tail, required this.within});

  final Offset point;
  final double tail;
  final Rect within;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(within.size);

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (point.dx - child.width * tail).clamp(
      within.left,
      max(within.left, within.right - child.width),
    ),
    max(within.top, point.dy - child.height),
  );

  @override
  bool shouldRelayout(_Above old) =>
      old.point != point || old.tail != tail || old.within != within;
}

/// What is said in the world, right above who says it, and the task of the
/// player.
class _WorldWords extends StatelessWidget {
  const _WorldWords({
    required this.sceneOf,
    required this.clock,
    required this.stage,
    required this.inside,
  });

  final Scene Function(Tale tale) sceneOf;
  final StoryClock clock;
  final Rect stage;
  final Rect inside;

  @override
  Widget build(BuildContext context) {
    final style = wordsStyle(context, stage);
    return ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) {
        final tale = moment.tale;
        // Where everybody is in the shot they talk in.
        Lens lensOf(Line line) {
          // What nobody said yet is nowhere, and needs no place.
          final frame = clock.at < line.from
              ? const Frame(1, Offset.zero)
              : sceneOf(tale).framing.at(
                  Take(
                    at: (line.from + line.until) / 2,
                    life: 0,
                    chosen: clock.chosen,
                  ),
                  stage: stage,
                  inside: inside,
                );
          return Lens(
            line.seen ?? tale.talks,
            size: stage.size * frame.closer,
            middle: stage.center + frame.by,
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            for (final (index, line) in tale.lines.indexed)
              CustomSingleChildLayout(
                key: ValueKey((tale, index)),
                delegate: _Above(
                  lensOf(line).of(line.above),
                  tail: line.tail,
                  within: stage,
                ),
                child: _Appears(
                  from: Alignment(line.tail * 2 - 1, 1),
                  child: moment.line == index
                      ? _Said(
                          text: line.textAfter(moment.chosen),
                          loud: line.loud,
                          letters: moment.letters,
                          style: style,
                        )
                      : null,
                ),
              ),
            Positioned.fromRect(
              // At the edge of the stage, near what it is about.
              rect: Rect.fromLTRB(
                stage.left,
                stage.top,
                stage.right - context.spacing.space2,
                stage.bottom,
              ),
              child: Align(
                alignment: Alignment.topRight,
                child: _Appears(
                  from: Alignment.centerRight,
                  slides: true,
                  child: switch ((tale.task, moment.done)) {
                    (final task?, final done?) => _Note(
                      task: task,
                      done: done,
                      style: style,
                    ),
                    _ => null,
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static TextStyle wordsStyle(BuildContext context, Rect stage) =>
      Theme.of(context).textTheme.titleMedium!.technical.copyWith(
        fontSize: (stage.width * 0.024).clamp(13.0, 19.0),
        height: 1.25,
        color: StoryColors.words,
      );

  /// Words in the game have a hard shadow, one of their pixels down and to the
  /// right.
  static TextStyle shadowed(TextStyle style) => style.copyWith(
    shadows: [
      Shadow(
        color: StoryColors.wordShadow,
        offset: Offset(style.fontSize! / 10, style.fontSize! / 10),
      ),
    ],
  );
}

/// Comes in from [from] and goes back there.
class _Appears extends StatelessWidget {
  const _Appears({
    required this.from,
    required this.child,
    this.slides = false,
  });

  final Alignment from;

  /// Whether it slides in from the edge there instead of growing out of a
  /// point.
  final bool slides;
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 160),
    switchInCurve: slides ? Curves.easeOutCubic : Curves.easeOutBack,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, previous) =>
        Stack(alignment: from, children: [...previous, ?current]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation.drive(_seen),
      child: slides
          ? Slide(
              position: animation.drive(
                Tween(begin: Offset(from.x, from.y) * 0.4, end: Offset.zero),
              ),
              child: child,
            )
          : ScaleTransition(
              scale: animation.drive(Tween(begin: 0.7, end: 1)),
              alignment: from,
              child: child,
            ),
    ),
    child: child ?? const SizedBox.shrink(),
  );

  /// The curve goes past its end, which light cannot.
  static final _seen = Animatable<double>.fromCallback(
    (value) => (value * 1.6).clamp(0, 1),
  );
}

/// A line over somebody's head, on the dark glass that names have in the game.
class _Said extends StatelessWidget {
  const _Said({
    required this.text,
    required this.loud,
    required this.letters,
    required this.style,
  });

  final String text;
  final bool loud;
  final int letters;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize! * (loud ? 1.9 : 1);
    return Padding(
      padding: EdgeInsets.only(bottom: size * 0.4),
      child: ColoredBox(
        color: StoryColors.glass,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: size * 0.55,
            vertical: size * 0.28,
          ),
          child: _Written(
            text,
            letters: min(letters, text.length),
            style: _WorldWords.shadowed(style.copyWith(fontSize: size)),
          ),
        ),
      ),
    );
  }
}

/// A plate with a light edge above and a dark one below, all of whole pixels.
class _PlatePainter extends CustomPainter {
  const _PlatePainter({
    required this.pixel,
    required this.fill,
    required this.light,
    required this.dark,
  });

  final double pixel;
  final Color fill;
  final Color light;
  final Color dark;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    void rect(Rect rect, Color color) =>
        canvas.drawRect(rect, Paint()..color = color);
    final inside = whole.deflate(pixel);
    rect(whole, StoryColors.black);
    rect(inside, fill);
    rect(Rect.fromLTWH(pixel, pixel, inside.width, pixel), light);
    rect(Rect.fromLTWH(pixel, pixel, pixel, inside.height), light);
    rect(
      Rect.fromLTWH(pixel, inside.bottom - pixel, inside.width, pixel),
      dark,
    );
    rect(
      Rect.fromLTWH(inside.right - pixel, pixel, pixel, inside.height),
      dark,
    );
  }

  @override
  bool shouldRepaint(_PlatePainter old) =>
      old.pixel != pixel ||
      old.fill != fill ||
      old.light != light ||
      old.dark != dark;
}

/// The quest of the player, which comes in at the corner as an advancement
/// does.
class _Note extends StatelessWidget {
  const _Note({required this.task, required this.done, required this.style});

  final Task task;
  final bool done;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    final words = _WorldWords.shadowed(style.copyWith(fontSize: size * 0.92));
    return CustomPaint(
      painter: _PlatePainter(
        pixel: (size / 8).roundToDouble().clamp(1, 3),
        fill: StoryColors.note,
        light: StoryColors.stoneLight,
        dark: StoryColors.stoneDark,
      ),
      child: Padding(
        padding: EdgeInsets.all(size * 0.65),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: size * 0.65,
          children: [
            PixelDrawing(task.icon, size: size * 2.2),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Swaps(
                  shows: done,
                  child: Text(
                    done ? "Quest complete" : "Quest",
                    textScaler: TextScaler.noScaling,
                    style: words.copyWith(color: StoryColors.quest),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: size * 0.8,
                  children: [
                    Text(
                      task.text,
                      textScaler: TextScaler.noScaling,
                      style: words,
                    ),
                    _Counts(done: done, style: words),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A drawing out of the sheet with the pixels of the world.
class PixelDrawing extends ConsumerWidget {
  const PixelDrawing(this.name, {required this.size, super.key});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pixels = ref.watch(storyPixelsProvider).value;
    return CustomPaint(
      size: Size.square(size),
      painter: pixels == null
          ? null
          : _DrawingPainter(
              pixels,
              name,
              MediaQuery.devicePixelRatioOf(context),
            ),
    );
  }
}

class _DrawingPainter extends CustomPainter {
  const _DrawingPainter(this.pixels, this.name, this.sharpness);

  final Pixels pixels;
  final String name;

  /// How many pixels of the screen one here has.
  final double sharpness;

  // The eyes and the mouth of a face move in the world, so they are not on the
  // drawing of a head.
  static const _face = [
    ("eye white", Rect.fromLTWH(1, 3, 1, 2)),
    ("iris", Rect.fromLTWH(2, 3, 1, 2)),
    ("iris", Rect.fromLTWH(5, 3, 1, 2)),
    ("eye white", Rect.fromLTWH(6, 3, 1, 2)),
    ("mouth", Rect.fromLTWH(3, 6, 2, 1)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Every pixel gets a whole number of those of the screen, so all are equal.
    final wide = pixels[name].width;
    final pixel = max(1, (size.width * sharpness / wide).round()) / sharpness;
    final left = ((size.width - wide * pixel) / 2 * sharpness).round();
    canvas.translate(left / sharpness, left / sharpness);
    pixels.drawOn(canvas, name, Offset.zero & Size.square(wide * pixel));
    const front = " front";
    if (!name.endsWith(front)) return;
    final who = name.substring(0, name.length - front.length);
    for (final (part, Rect(:left, :top, :width, :height)) in _face) {
      pixels.drawOn(
        canvas,
        part == "iris" ? "$who iris" : part,
        Rect.fromLTWH(left * pixel, top * pixel, width * pixel, height * pixel),
      );
    }
  }

  @override
  bool shouldRepaint(_DrawingPainter old) =>
      old.pixels != pixels || old.name != name || old.sharpness != sharpness;
}

/// How often it is done, of the one time it takes.
class _Counts extends StatelessWidget {
  const _Counts({required this.done, required this.style});

  final bool done;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Swaps(
        shows: done,
        child: Text(
          done ? "1" : "0",
          style: style,
          textScaler: TextScaler.noScaling,
        ),
      ),
      Text(" / 1", style: style, textScaler: TextScaler.noScaling),
    ],
  );
}

/// Lets what was here go up and away when it [shows] something else.
class _Swaps extends StatelessWidget {
  const _Swaps({required this.shows, required this.child});

  final Object shows;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      transitionBuilder: (child, animation) => Slide(
        position: animation.drive(
          Tween(
            begin: Offset(0, child.key == ValueKey(shows) ? 1 : -1),
            end: Offset.zero,
          ),
        ),
        child: child,
      ),
      child: KeyedSubtree(key: ValueKey(shows), child: child),
    ),
  );
}

/// The answers of the player. Pointing at one lets the story wait.
class _Answers extends StatelessWidget {
  const _Answers({required this.clock, required this.stage});

  final StoryClock clock;
  final Rect stage;

  @override
  Widget build(BuildContext context) {
    final style = _WorldWords.wordsStyle(context, stage);
    final size = style.fontSize!;
    // In a narrow world they stand below each other.
    final narrow = stage.width < 520 && stage.height > stage.width * 0.9;
    return ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) {
        final question = moment.tale.question;
        if (question == null) return const SizedBox.shrink();
        return CustomSingleChildLayout(
          delegate: _Above(
            Offset(stage.center.dx, stage.bottom - stage.height * 0.05),
            tail: 0.5,
            within: stage.deflate(6),
          ),
          child: MouseRegion(
            onEnter: (_) => clock.lingers = true,
            onExit: (_) => clock.lingers = false,
            child: Flex(
              direction: narrow ? Axis.vertical : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              spacing: size * 0.5,
              children: [
                for (final (index, answer) in question.answers.indexed)
                  _Appears(
                    from: Alignment.bottomCenter,
                    child: moment.offers
                        ? _Answer(
                            key: ValueKey(answer),
                            text: answer,
                            chosen: moment.chosen == index,
                            style: style,
                            onFocusChange: (on) => clock.lingers = on,
                            onPressed: moment.asks
                                ? () => clock.choose(index)
                                : null,
                          )
                        : null,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A button as the game has them: a plate cut out of stone.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.text,
    required this.chosen,
    required this.style,
    required this.onFocusChange,
    required this.onPressed,
    super.key,
  });

  final String text;
  final bool chosen;
  final TextStyle style;
  final ValueChanged<bool> onFocusChange;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    return Pressable(
      radius: 0,
      label: text,
      selected: chosen,
      fill: StoryColors.stone,
      color: StoryColors.words,
      onFocusChange: onFocusChange,
      onPressed: onPressed,
      child: CustomPaint(
        painter: _PlatePainter(
          pixel: (size / 8).roundToDouble().clamp(1, 3),
          fill: chosen ? StoryColors.stoneChosen : StoryColors.stone,
          light: chosen ? StoryColors.stoneLightChosen : StoryColors.stoneLight,
          dark: chosen ? StoryColors.stoneDarkChosen : StoryColors.stoneDark,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: size * 0.95,
            vertical: size * 0.6,
          ),
          child: Text(
            text,
            textScaler: TextScaler.noScaling,
            style: _WorldWords.shadowed(style),
          ),
        ),
      ),
    );
  }
}
