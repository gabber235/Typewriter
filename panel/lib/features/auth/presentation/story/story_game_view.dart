part of "story_stage.dart";

/// The game as a player sees it: the world, and what the page made happen there.
class _StoryGame extends StatelessWidget {
  const _StoryGame({required this.clock, required this.world});

  final StoryClock clock;

  /// The drawing of the world, once it is read.
  final LottieComposition? world;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final style = Theme.of(context).textTheme.labelLarge!
            .copyWith(fontSize: max(11, size.width * 0.0245), height: 1.3);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size.width * 0.032),
            color: world == null ? _StoryColors.sky : null,
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow.withValues(alpha: 0.22),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            // As one picture. Otherwise the evening shows at the edge of the night.
            clipBehavior: Clip.antiAliasWithSaveLayer,
            borderRadius: BorderRadius.circular(size.width * 0.032),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  opacity: world == null ? 0 : 1,
                  duration: const Duration(milliseconds: 400),
                  child: switch (world) {
                    null => null,
                    final file => _WorldView(file: file, clock: clock),
                  },
                ),
                ValueListenableBuilder(
                  valueListenable: clock.moment,
                  builder: (context, moment, _) => _GameTexts(
                    moment: moment,
                    size: size,
                    style: style,
                    onChoose: clock.choose,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WorldView extends HookWidget {
  const _WorldView({required this.file, required this.clock});

  final LottieComposition file;
  final StoryClock clock;

  @override
  Widget build(BuildContext context) {
    final painter = useMemoized(
      () => StoryWorldPainter(file: file, clock: clock),
      [file, clock],
    );
    return RepaintBoundary(child: CustomPaint(painter: painter));
  }
}

/// What is written in the game: speech, answers, the quest and the subtitle.
class _GameTexts extends StatelessWidget {
  const _GameTexts({
    required this.moment,
    required this.size,
    required this.style,
    required this.onChoose,
  });

  final StoryMoment moment;
  final Size size;
  final TextStyle style;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final page = moment.page;
    final gap = style.fontSize!;
    bool tells(StoryPiece piece) => page?.piece == piece && moment.written > 0;
    return Stack(
      children: [
        Positioned(
          left: size.width * 0.5,
          right: size.width * 0.04,
          bottom: size.height * 0.62,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: _Shown(
              from: Alignment.bottomLeft,
              child: tells(StoryPiece.conversation)
                  ? _Bubble(
                      key: ValueKey(page!.text),
                      letter: gap,
                      child: _Written(
                        page.text,
                        letters: moment.written,
                        style: style.copyWith(color: _StoryColors.bubbleInk),
                      ),
                    )
                  : null,
            ),
          ),
        ),
        Positioned(
          left: size.width * 0.045,
          top: size.height * 0.4,
          width: size.width * 0.34,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: gap * 0.5,
            children: [
              for (final (index, choice)
                  in (page?.choices ?? const <String>[]).indexed)
                _Shown(
                  from: Alignment.centerLeft,
                  child: moment.written > _before(page!, index)
                      ? _Choice(
                          text: choice,
                          letters: moment.written - _before(page, index),
                          style: style,
                          chosen: moment.chosen == index,
                          onPressed: moment.asks ? () => onChoose(index) : null,
                        )
                      : null,
                ),
            ],
          ),
        ),
        Positioned(
          left: size.width * 0.045,
          top: size.width * 0.045,
          child: _Shown(
            from: Alignment.topLeft,
            child: tells(StoryPiece.quest)
                ? _QuestCard(moment: moment, style: style)
                : null,
          ),
        ),
        Positioned(
          left: size.width * 0.1,
          right: size.width * 0.1,
          top: 0,
          // In the upper bar of the film.
          height: size.height * 0.1,
          child: Center(
            child: _Shown(
              from: Alignment.center,
              child: moment.plays
                  ? Text(
                      page!.text,
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: style.copyWith(color: _StoryColors.onGlass),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  static int _before(StoryPage page, int choice) => page.choices
      .take(choice)
      .fold(page.text.length, (sum, other) => sum + other.length);
}

/// Grows [child] out of one side, and lets it go again when it is null.
class _Shown extends StatelessWidget {
  const _Shown({required this.from, required this.child});

  final Alignment from;
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 160),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, previous) =>
        Stack(alignment: from, children: [...previous, ?current]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: animation.drive(Tween(begin: 0.86, end: 1)),
        alignment: from,
        child: child,
      ),
    ),
    child: child ?? const SizedBox.shrink(),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.letter, required this.child, super.key});

  /// How large its letters are, which its room follows.
  final double letter;

  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _BubblePainter(),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: letter * 0.72,
        vertical: letter * 0.5,
      ),
      child: child,
    ),
  );
}

/// A bubble with a tail in steps, as everything here is made of blocks.
class _BubblePainter extends CustomPainter {
  const _BubblePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final block = Paint()..color = _StoryColors.bubble;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5)),
        block,
      )
      ..drawRect(Rect.fromLTWH(18, size.height - 1, 14, 6), block)
      ..drawRect(Rect.fromLTWH(18, size.height + 4, 7, 5), block);
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}

/// An answer of the player. Pressing it answers right away; the story also goes
/// on without that.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.text,
    required this.letters,
    required this.style,
    required this.chosen,
    required this.onPressed,
  });

  final String text;
  final int letters;
  final TextStyle style;
  final bool chosen;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: onPressed == null ? MouseCursor.defer : SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: Shine(
        active: onPressed != null,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            horizontal: style.fontSize! * 0.66,
            vertical: style.fontSize! * 0.42,
          ),
          decoration: BoxDecoration(
            color: chosen ? _StoryColors.flame : _StoryColors.glass,
            borderRadius: BorderRadius.circular(6),
          ),
          child: _Written(
            text,
            letters: letters,
            style: style.copyWith(
              color: chosen ? _StoryColors.bubbleInk : _StoryColors.onGlass,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The quest in the corner of the game, which counts the lamps.
class _QuestCard extends StatelessWidget {
  const _QuestCard({required this.moment, required this.style});

  final StoryMoment moment;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: size * 0.72,
        vertical: size * 0.55,
      ),
      decoration: BoxDecoration(
        color: _StoryColors.glass,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: size * 0.5,
        children: [
          _Written(
            moment.page!.text,
            letters: moment.written,
            style: style.copyWith(color: _StoryColors.onGlass),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: size * 0.4,
            children: [
              for (var lamp = 0; lamp < lampsLitAfter.length; lamp++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: size * 0.95,
                  height: size * 0.95,
                  decoration: BoxDecoration(
                    color: lamp < moment.lamps
                        ? _StoryColors.flame
                        : _StoryColors.onGlass.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
