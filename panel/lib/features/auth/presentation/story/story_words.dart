part of "story_stage.dart";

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
            style: style.copyWith(color: StoryColors.unseen),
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
  const _WorldWords({required this.clock, required this.stage});

  final StoryClock clock;
  final Rect stage;

  @override
  Widget build(BuildContext context) {
    // Where everybody is in the shot they talk in. The words stay there, also
    // while the camera breathes.
    final lens = Lens(Director.wide, size: stage.size, middle: stage.center);
    final style = wordsStyle(context, stage);
    return ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) {
        final says = moment.says;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final speaker in StorySpeaker.values)
              CustomSingleChildLayout(
                delegate: _Above(
                  lens.of(switch (speaker) {
                    StorySpeaker.pip => Spot(x: -1.05, y: 1.32, z: 1.8),
                    StorySpeaker.mum => Spot(x: 2.0, y: 2.35, z: 1),
                  }),
                  tail: speaker == StorySpeaker.pip ? 0.3 : 0.62,
                  within: stage,
                ),
                child: _Appears(
                  from: speaker == StorySpeaker.pip
                      ? const Alignment(-0.4, 1)
                      : const Alignment(0.24, 1),
                  child: says?.by == speaker
                      ? _Bubble(
                          key: ValueKey(says!.text),
                          tail: speaker == StorySpeaker.pip ? 0.3 : 0.62,
                          letter: style.fontSize! * (says.loud ? 1.9 : 1),
                          child: _Written(
                            says.text,
                            letters: says.letters,
                            style: style.copyWith(
                              fontSize: style.fontSize! * (says.loud ? 1.9 : 1),
                              color: StoryColors.bubbleInk,
                            ),
                          ),
                        )
                      : null,
                ),
              ),
            Positioned(
              left: stage.left + stage.width * 0.08,
              top: stage.top + stage.height * 0.08,
              child: _Appears(
                from: Alignment.centerLeft,
                child: switch (moment.scared) {
                  final scared? => _Task(scared: scared, style: style),
                  null => null,
                },
              ),
            ),
          ],
        );
      },
    );
  }

  static TextStyle wordsStyle(BuildContext context, Rect stage) =>
      Theme.of(context).textTheme.titleMedium!.copyWith(
        fontSize: (stage.width * 0.024).clamp(13.0, 19.0),
        height: 1.25,
      );
}

/// Comes in from [from] and goes back there.
class _Appears extends StatelessWidget {
  const _Appears({required this.from, required this.child});

  final Alignment from;
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 160),
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, previous) =>
        Stack(alignment: from, children: [...previous, ?current]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation.drive(_seen),
      child: ScaleTransition(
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

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.letter,
    required this.tail,
    required this.child,
    super.key,
  });

  /// How large its letters are, which its room follows.
  final double letter;
  final double tail;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _BubblePainter(tail: tail, block: letter * 0.34),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        letter * 0.8,
        letter * 0.5,
        letter * 0.8,
        letter * 0.5 + letter * 0.68,
      ),
      child: child,
    ),
  );
}

/// A bubble with corners and a tail in steps, as everything here is made of
/// blocks.
class _BubblePainter extends CustomPainter {
  const _BubblePainter({required this.tail, required this.block});

  final double tail;
  final double block;

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - 2 * block;
    final x = size.width * tail;
    final shape = Path()
      ..addRect(Rect.fromLTRB(block, 0, size.width - block, bottom))
      ..addRect(Rect.fromLTRB(0, block, size.width, bottom - block))
      ..addRect(
        Rect.fromLTWH(x - 1.5 * block, bottom - 1, 3 * block, block + 1),
      )
      ..addRect(Rect.fromLTWH(x - 0.5 * block, bottom, block, 2 * block));
    canvas
      ..drawPath(
        shape.shift(Offset(0, block * 0.6)),
        Paint()..color = StoryColors.bubbleShadow,
      )
      ..drawPath(shape, Paint()..color = StoryColors.bubble);
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.tail != tail || old.block != block;
}

/// What the player has to do, and how far that is.
class _Task extends StatelessWidget {
  const _Task({required this.scared, required this.style});

  final int scared;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    final done = scared > 0;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: size * 0.8,
        vertical: size * 0.55,
      ),
      decoration: BoxDecoration(
        color: StoryColors.glass,
        borderRadius: BorderRadius.circular(size * 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: size * 0.6,
        children: [
          _Tick(done: done, size: size * 1.15, color: StoryColors.flame),
          Text(
            "Scare a miner",
            textScaler: TextScaler.noScaling,
            style: style.copyWith(color: StoryColors.onGlass),
          ),
          _Counts(
            scared: scared,
            style: style.copyWith(
              color: done ? StoryColors.flame : StoryColors.onGlass,
            ),
          ),
        ],
      ),
    );
  }
}

/// A box that gets its tick with a little jump.
class _Tick extends StatelessWidget {
  const _Tick({required this.done, required this.size, required this.color});

  final bool done;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: done ? 1 : 0.28),
      borderRadius: BorderRadius.circular(size * 0.22),
    ),
    child: AnimatedScale(
      scale: done ? 1 : 0,
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
      child: Icon(
        Icons.check_rounded,
        size: size * 0.86,
        color: StoryColors.bubbleInk,
      ),
    ),
  );
}

/// How often it is done, of the one time it takes.
class _Counts extends StatelessWidget {
  const _Counts({required this.scared, required this.style});

  final int scared;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Swaps(
        shows: scared,
        child: Text("$scared", style: style, textScaler: TextScaler.noScaling),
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

/// The two answers of the player. Pointing at one lets the story wait.
class _Answers extends StatelessWidget {
  const _Answers({
    required this.clock,
    required this.stage,
    required this.resting,
  });

  final StoryClock clock;
  final Rect stage;

  /// Whether the story stands still, and an answer shows how that would end.
  final bool resting;

  @override
  Widget build(BuildContext context) {
    final lens = Lens(Director.wide, size: stage.size, middle: stage.center);
    final style = _WorldWords.wordsStyle(context, stage);
    final size = style.fontSize!;
    // In a narrow world they would cover who talks.
    final narrow = stage.width < 520 && stage.height > stage.width * 0.9;
    final below = resting || narrow;
    return ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) {
        // An answer that is given shows as given for a moment.
        final shows =
            moment.asks ||
            (moment.card == StoryCard.options && moment.chosen != null);
        return CustomSingleChildLayout(
          delegate: _Above(
            below
                ? Offset(
                    stage.center.dx,
                    stage.bottom - stage.height * (narrow ? 0.12 : 0.08),
                  )
                : lens.of(Spot(x: -1.1, y: 1.75, z: 1.8)),
            tail: below ? 0.5 : 0.7,
            within: stage.deflate(6),
          ),
          child: MouseRegion(
            onEnter: (_) => clock.lingers = true,
            onExit: (_) => clock.lingers = false,
            child: Flex(
              direction: below && !narrow ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: size * 0.45,
              children: [
                for (final (index, answer) in storyAnswers.indexed)
                  _Appears(
                    from: Alignment.centerLeft,
                    child: shows
                        ? Pressable(
                            key: ValueKey(answer),
                            radius: size * 0.45,
                            fill: moment.chosen == index
                                ? StoryColors.flame
                                : StoryColors.glass,
                            color: moment.chosen == index
                                ? StoryColors.bubbleInk
                                : StoryColors.onGlass,
                            label: answer,
                            selected: moment.chosen == index,
                            onFocusChange: (on) => clock.lingers = on,
                            onPressed: moment.asks
                                ? () => clock.choose(index)
                                : null,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: size * 0.75,
                                vertical: size * (narrow ? 0.8 : 0.45),
                              ),
                              child: Text(
                                answer,
                                textScaler: TextScaler.noScaling,
                                style: style.copyWith(
                                  color: moment.chosen == index
                                      ? StoryColors.bubbleInk
                                      : StoryColors.onGlass,
                                ),
                              ),
                            ),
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
