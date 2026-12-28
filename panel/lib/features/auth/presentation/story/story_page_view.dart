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
            style: style.copyWith(color: _StoryColors.untyped),
          ),
        ],
      ),
      style: style,
      textScaler: TextScaler.noScaling,
    );
  }
}

/// The page in the typewriter, with what it types.
class _StoryPaper extends StatelessWidget {
  const _StoryPaper({required this.clock});

  final StoryClock clock;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final size = max(9.5, width * 0.066);
      final style = Theme.of(context).textTheme.bodyMedium!.technical.copyWith(
        fontSize: size,
        height: 1.4,
        letterSpacing: 0,
        color: _StoryColors.ink,
      );
      return Container(
        height: width * 0.76,
        padding: EdgeInsets.fromLTRB(
          width * 0.07,
          width * 0.055,
          width * 0.04,
          0,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(width * 0.03),
          ),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _StoryColors.paper,
            stops: [0, 0.75, 1],
          ),
        ),
        child: ValueListenableBuilder(
          valueListenable: clock.moment,
          builder: (context, moment, _) => _Swap(
            // A new page comes when something else is told.
            key: const ValueKey("paper"),
            shows: moment.page?.copyWith(choices: const []),
            child: switch (moment.page) {
              null => const SizedBox.shrink(),
              final page => _lines(page, moment, style),
            },
          ),
        ),
      );
    },
  );

  Widget _lines(StoryPage page, StoryMoment moment, TextStyle style) {
    var before = page.text.length;
    // What does not fit goes on behind the roller.
    return OverflowBox(
      alignment: Alignment.topLeft,
      maxHeight: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            page.heading,
            textScaler: TextScaler.noScaling,
            style: style.copyWith(color: _StoryColors.blueInk),
          ),
          _Written(page.text, letters: moment.written, style: style),
          for (final (index, choice) in page.choices.indexed)
            if (moment.written >
                (before += index == 0 ? 0 : page.choices[index - 1].length))
              _Written(
                "> $choice",
                letters: moment.written - before + 2,
                style: style.copyWith(
                  color: moment.chosen == index
                      ? _StoryColors.blueInk
                      : _StoryColors.ink,
                ),
              ),
        ],
      ),
    );
  }
}

/// Lets what was here go up and away when it [shows] something else.
class _Swap extends StatelessWidget {
  const _Swap({required this.shows, required this.child, super.key});

  final Object? shows;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) => Slide(
            // The next page waits below, the last one leaves at the top.
            position: AlwaysStoppedAnimation(
              Offset(
                0,
                (1 - animation.value) *
                    (animation.status == AnimationStatus.reverse ? -0.5 : 0.25),
              ),
            ),
            child: child,
          ),
        ),
      ),
      child: KeyedSubtree(key: ValueKey(shows), child: child),
    ),
  );
}
