import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A review with too much in it to read from top to bottom: everything that
/// changed by its place on the left, and what changed in one of them on the
/// right. Where there is no room for both, the one leads to the other.
///
/// The search keeps the keyboard, and the arrows go through the list from
/// there.
class RealmReviewBrowser extends HookWidget {
  const RealmReviewBrowser({
    required this.review,
    required this.view,
    required this.look,
    required this.openLocation,
    this.above = const [],
    this.below = const [],
    super.key,
  });

  final RealmReview review;
  final ReviewView view;
  final RealmReviewView look;
  final void Function(skir.ValueLocation) openLocation;

  /// What the list starts with besides the changes themselves.
  final List<Widget> above;
  final List<Widget> below;

  static const _listWidth = 408.0;

  /// The narrowest place that fits the list and the differences.
  static const _beside = 820.0;

  @override
  Widget build(BuildContext context) {
    final query = useTextEditingController(text: view.typed);
    useEffect(() {
      void typed() => look.search(query.text);
      query.addListener(typed);
      return () => query.removeListener(typed);
    }, [query, look]);
    final lines = useMemoized(() => review.outline(view), [
      review,
      view.typed,
      view.focus,
      view.folded,
    ]);
    final stops = lines.where((line) => line.id != null).toList();
    final chosen =
        stops.firstWhereOrNull((line) => line.id == view.chosen) ??
        stops.firstOrNull;
    final outline = useMemoized(GlobalKey<SliverReviewOutlineState>.new);
    final scroll = useScrollController();
    final entered = useState(false);

    void choose(ReviewLine line) {
      look.choose(line.id);
      if (scroll.hasClients) scroll.jumpTo(0);
    }

    void step(TraversalDirection direction) {
      if (chosen == null) return;
      final at = stops.indexOf(chosen);
      switch ((direction, chosen)) {
        case (TraversalDirection.up || TraversalDirection.down, _):
          final next = stops.elementAtOrNull(
            max(0, at + (direction == TraversalDirection.down ? 1 : -1)),
          );
          if (next == null) return;
          choose(next);
          outline.currentState?.reveal(next.id!);
        case (
          TraversalDirection.left,
          ReviewPlaceLine(open: true, :final place),
        ):
          look.fold(place);
        case (
          TraversalDirection.right,
          ReviewPlaceLine(open: false, :final place),
        ):
          look.fold(place);
        case (TraversalDirection.left, _):
          final around = stops
              .take(at)
              .lastWhereOrNull(
                (it) =>
                    it is ReviewPlaceLine &&
                    it.resources.toSet().containsAll(chosen.resources),
              );
          if (around == null) return;
          choose(around);
          outline.currentState?.reveal(around.id!);
        case (TraversalDirection.right, _):
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final beside = constraints.maxWidth >= _beside;
        void go() {
          switch (chosen) {
            case null:
              return;
            case _ when !beside:
              entered.value = true;
            case ReviewPlaceLine(:final place):
              look.fold(place);
            case ReviewedLine(:final reviewed)
                when reviewed.kind != ReviewedKind.removed:
              openLocation(
                reviewed.findings.firstOrNull?.primary ?? reviewed.id.whole,
              );
            case _:
          }
        }

        final list = ManagedActionSet(
          shortcuts: [
            if (chosen != null) ...[
              ActionShortcut.direction(
                command: SearchCommands.highlightResult,
                label: "Go through",
                priority: 90,
                onDirection: (_, direction) => step(direction),
              ),
              ActionShortcut(
                command: SearchCommands.useResult,
                label: switch (chosen) {
                  _ when !beside => "Look at it",
                  ReviewPlaceLine(open: true) => "Close",
                  _ => "Open",
                },
                priority: 80,
                onInvoke: (_) => go(),
              ),
            ],
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                ),
                child: _Search(query: query, onStep: step, onUse: go),
              ),
              _Focuses(review: review, focus: view.focus, onFocus: look.look),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.spacing.space2,
                    0,
                    context.spacing.space2,
                    context.spacing.space2,
                  ),
                  child: FocusBlock(
                    onMove: step,
                    onActivate: go,
                    builder: (context, _, enter) => _list(
                      context,
                      lines: lines,
                      chosen: chosen,
                      outline: outline,
                      onChosen: (line) {
                        choose(line);
                        if (beside) return enter();
                        entered.value = true;
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
        Widget? detail({Widget? leading}) => chosen == null
            ? null
            : RealmReviewDetail(
                line: chosen,
                review: review,
                openLocation: openLocation,
                scroll: scroll,
                leading: leading,
              );
        final page = !beside && entered.value ? chosen : null;
        return Actions(
          actions: {
            // The keyboard stays in the list, so the pages are of the other.
            ScrollIntent: CallbackAction<ScrollIntent>(
              onInvoke: (intent) {
                if (!scroll.hasClients) return null;
                final position = scroll.position;
                final by =
                    position.viewportDimension *
                    (intent.type == ScrollIncrementType.page ? 0.85 : 0.1) *
                    (intent.direction == AxisDirection.up ? -1 : 1);
                return position.moveTo(
                  position.pixels + by,
                  clamp: true,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? null
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                );
              },
            ),
          },
          child: beside
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: _listWidth, child: list),
                    Expanded(child: _DetailSheet(child: detail())),
                  ],
                )
              : DrillIn(
                  page: page == null ? "list" : "detail",
                  depth: page == null ? 0 : 1,
                  child: page == null
                      ? list
                      : detail(
                          leading: Button.icon(
                            label: "Back",
                            icon: const Icon(Icons.arrow_back_rounded),
                            strength: ButtonStrength.plain,
                            onPressed: () => entered.value = false,
                          ),
                        )!,
                ),
        );
      },
    );
  }

  Widget _list(
    BuildContext context, {
    required List<ReviewLine> lines,
    required ReviewLine? chosen,
    required GlobalKey<SliverReviewOutlineState> outline,
    required ValueChanged<ReviewLine> onChosen,
  }) => CustomScrollView(
    primary: false,
    slivers: [
      SliverMainAxisGroup(
        slivers: [
          ...above,
          SliverReviewOutline(
            key: outline,
            lines: lines,
            review: review,
            chosen: chosen?.id,
            onChosen: onChosen,
            onFolded: (line) => look.fold(line.place),
          ),
          if (lines.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(context.spacing.space4),
                child: Text(
                  view.typed.isEmpty
                      ? "Nothing of this kind changed"
                      : "Nothing matches “${view.typed}”",
                  textAlign: TextAlign.center,
                  style: context.theme.textTheme.bodySmall?.copyWith(
                    color: context.colors.contentSecondary,
                  ),
                ),
              ),
            ),
          ...below,
        ],
      ),
    ],
  );
}

/// Narrows the list below it, and goes through it without leaving the text.
class _Search extends HookWidget {
  const _Search({
    required this.query,
    required this.onStep,
    required this.onUse,
  });

  final TextEditingController query;
  final ValueChanged<TraversalDirection> onStep;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) => FilterField(
    controller: query,
    hint: "Find a change",
    // A text field keeps these keys from every shortcut around it.
    focusNode: useFocusNode(onKeyEvent: (_, event) => _pressed(event)),
    // On a phone its keyboard would cover half of the list.
    autofocus: !context.isMobile,
  );

  KeyEventResult _pressed(KeyEvent event) {
    final composing = query.value.composing;
    if (event is KeyUpEvent || composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final arrow = SearchCommands.highlightResult.read(event)?.argument;
    if (arrow is TraversalDirection) {
      onStep(arrow);
      return KeyEventResult.handled;
    }
    // Holding the key that opened the review must not open what is in it.
    if (event is KeyDownEvent && SearchCommands.useResult.read(event) != null) {
      onUse();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// The place of the differences, a little deeper than the list.
class _DetailSheet extends StatelessWidget {
  const _DetailSheet({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      right: context.spacing.space2,
      bottom: context.spacing.space2,
    ),
    child: ClipRRect(
      borderRadius: context.shapes.mediumBorderRadius,
      child: ColoredBox(
        color: context.colors.canvas,
        child: Surface(
          color: context.colors.canvas,
          foreground: context.colors.contentPrimary,
          secondaryForeground: context.colors.contentSecondary,
          child: child ?? const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// How much there is of each kind. Pressing one leaves only that, and pressing
/// it again brings everything back.
class _Focuses extends StatelessWidget {
  const _Focuses({
    required this.review,
    required this.focus,
    required this.onFocus,
  });

  final RealmReview review;
  final ReviewFocus focus;
  final ValueChanged<ReviewFocus> onFocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.spacing.space4,
      0,
      context.spacing.space2,
      context.spacing.space2,
    ),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (kind, name, color) in [
          (ReviewFocus.concerns, "To check", context.colors.warning),
          (ReviewFocus.added, "New", context.colors.success),
          (ReviewFocus.changed, "Changed", context.colors.brand),
          (ReviewFocus.removed, "Removed", context.colors.danger),
        ])
          if (review.count(kind) case final count when count > 0)
            ToggleChip(
              label: "$name $count",
              color: color,
              selected: focus == kind,
              onChanged: (on) => onFocus(on ? kind : ReviewFocus.all),
            ),
      ],
    ),
  );
}
