import "package:typewriter_panel/typewriter_panel.dart";

/// A word a page has to teach.
@immutable
final class Term<T> {
  const Term({
    required this.about,
    required this.mark,
    required this.label,
    required this.meaning,
    required this.detail,
  });

  /// What the picture lights up for it.
  final T about;

  /// The mark the word has everywhere on the page.
  final Widget mark;
  final String label;

  /// What it is, in one line with an example somebody knows.
  final String meaning;

  /// One thing worth knowing about it.
  final String detail;
}

/// The words of a page, each with a card that teaches it.
///
/// Together they have one [picture], in which the word a person points at is
/// lit. So they learn how the words belong together, and not only what each of
/// them means. The card stays open from one word to the next and glides along.
/// It comes for the pointer, for the keyboard and for a touch alike, and a
/// screen reader hears the same words.
class TaughtTerms<T> extends HookWidget {
  const TaughtTerms({required this.terms, required this.picture, super.key});

  final List<Term<T>> terms;

  /// Draws how the terms belong together in [TeachingCard.pictureSize], with
  /// one of them lit. It moves from one to another by itself.
  final Widget Function(BuildContext context, T lit) picture;

  /// A pointer on its way to the next word may leave them this long.
  static const _patience = Duration(milliseconds: 160);

  @override
  Widget build(BuildContext context) {
    final row = useGlobalKey();
    final keys = useMemoized(() => [for (final _ in terms) GlobalKey()], [
      terms.length,
    ]);
    final open = useState(false);
    final current = useState(0);
    final place = useState(Rect.zero);
    final waiting = useRef<Timer?>(null);
    useEffect(
      () =>
          () => waiting.value?.cancel(),
      const [],
    );

    void after(Duration time, VoidCallback then) {
      waiting.value?.cancel();
      if (time == Duration.zero) return then();
      waiting.value = Timer(time, then);
    }

    void teach(int index) => after(Duration.zero, () {
      final box = keys[index].currentContext?.findRenderObject();
      final all = row.currentContext?.findRenderObject();
      if (box is! RenderBox || all is! RenderBox) return;
      place.value = MatrixUtils.transformRect(
        box.getTransformTo(all),
        Offset.zero & box.size,
      );
      current.value = index;
      open.value = true;
    });
    void close() => after(Duration.zero, () => open.value = false);

    final glides = open.value && !MediaQuery.disableAnimationsOf(context);
    return TapRegion(
      onTapOutside: (_) => close(),
      child: TweenAnimationBuilder(
        tween: RectTween(end: place.value),
        duration: glides ? const Duration(milliseconds: 280) : Duration.zero,
        curve: Curves.easeOutCubic,
        builder: (context, part, child) => PointingPortal(
          shown: open.value,
          side: CardSide.below,
          part: part,
          card: TeachingCard(
            terms: terms,
            current: current.value,
            picture: picture(context, terms[current.value].about),
          ),
          child: child!,
        ),
        child: GlidingWrap(
          key: row,
          spacing: context.spacing.space1,
          runSpacing: context.spacing.space1,
          children: [
            for (final (index, term) in terms.indexed)
              MouseRegion(
                key: keys[index],
                onEnter: (_) => open.value
                    ? teach(index)
                    : after(PointingPortal.delay, () => teach(index)),
                onExit: (_) => after(_patience, close),
                child: Pressable(
                  label: "${term.label}: ${term.meaning} ${term.detail}",
                  onPressed: () => teach(index),
                  onFocusChange: (focused) => focused ? teach(index) : close(),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.spacing.space1,
                      context.spacing.space1,
                      context.spacing.space2,
                      context.spacing.space1,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        term.mark,
                        Text(
                          term.label,
                          style: context.theme.textTheme.labelSmall?.copyWith(
                            color: context.colors.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A picture of a whole, and what one of its [terms] means.
///
/// It is as large as the longest of them needs, so it keeps its size.
class TeachingCard extends StatelessWidget {
  const TeachingCard({
    required this.terms,
    required this.current,
    required this.picture,
    super.key,
  });

  static const pictureSize = Size(316, 152);

  final List<Term<Object?>> terms;
  final int current;
  final Widget picture;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final colors = context.colors;
    final corners = context.shapes.largeBorderRadius.topLeft.x - 4;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        width: pictureSize.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(max(4, corners)),
              child: ColoredBox(
                color: colors.surface,
                child: Surface(
                  color: colors.surface,
                  child: SizedBox.fromSize(size: pictureSize, child: picture),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.spacing.space2,
                context.spacing.space3,
                context.spacing.space2,
                context.spacing.space2,
              ),
              child: Stack(
                children: [
                  for (final (index, term) in terms.indexed)
                    AnimatedOpacity(
                      opacity: index == current ? 1 : 0,
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      // The words before are gone when the next ones come.
                      curve: index == current
                          ? const Interval(0.4, 1, curve: Curves.easeOut)
                          : const Interval(0, 0.4, curve: Curves.easeOut),
                      child: _Meaning(term),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Meaning extends StatelessWidget {
  const _Meaning(this.term);

  final Term<Object?> term;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(term.label, style: texts.titleSmall),
        SizedBox(height: context.spacing.space1),
        Text(
          term.meaning,
          style: texts.bodyMedium?.copyWith(
            color: context.colors.contentPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          term.detail,
          style: texts.bodySmall?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
      ],
    );
  }
}
