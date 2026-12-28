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
    required this.heading,
    this.action,
    this.above = const [],
    this.below = const [],
    super.key,
  });

  final RealmReview review;
  final ReviewView view;
  final RealmReviewView look;
  final void Function(skir.ValueLocation) openLocation;

  /// Says how things stand, above everything else.
  final Widget heading;

  /// The one thing to do. On a phone it is at the bottom, in reach of a thumb.
  final Widget? action;

  /// What the list starts with besides the changes themselves.
  final List<Widget> above;
  final List<Widget> below;

  static const _listWidth = 404.0;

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
        final space = context.spacing;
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

        final search = _Search(
          query: query,
          onStep: chosen == null ? null : step,
          onUse: chosen == null ? null : go,
          useLabel: switch (chosen) {
            _ when !beside => "Look at it",
            ReviewPlaceLine(open: true) => "Close",
            _ => "Open",
          },
        );
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!beside)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  space.space4,
                  0,
                  space.space4,
                  space.space3,
                ),
                child: search,
              ),
            _Focuses(review: review, focus: view.focus, onFocus: look.look),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  space.space2,
                  0,
                  space.space2,
                  space.space2,
                ),
                child: FocusBlock(
                  onMove: step,
                  onActivate: go,
                  builder: (context, _, enter) => _list(
                    context,
                    lines: lines,
                    chosen: chosen,
                    outline: outline,
                    tellsNothing: !beside,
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
        );
        Widget? detail({Widget? leading}) => chosen == null
            ? null
            : RealmReviewDetail(
                line: chosen,
                review: review,
                openLocation: openLocation,
                onChosen: (reviewed) {
                  choose(ReviewedLine(reviewed, depth: 0));
                },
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
          child: _frame(
            context,
            beside: beside,
            search: beside ? search : null,
            child: beside
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: _listWidth, child: list),
                      Expanded(
                        child: _DetailSheet(
                          child: detail() ?? _nothing(context),
                        ),
                      ),
                    ],
                  )
                : DrillIn(
                    page: page == null ? "list" : "detail",
                    depth: page == null ? 0 : 1,
                    child: page == null
                        ? list
                        : _DetailSheet(
                            alone: true,
                            child: detail(
                              leading: Button.icon(
                                label: "Back",
                                icon: const Icon(Icons.arrow_back_rounded),
                                strength: ButtonStrength.plain,
                                onPressed: () => entered.value = false,
                              ),
                            )!,
                          ),
                  ),
          ),
        );
      },
    );
  }

  /// The heading and the action around [child]. The search stands between them
  /// in line with the differences, where there is room for it.
  Widget _frame(
    BuildContext context, {
    required bool beside,
    required Widget? search,
    required Widget child,
  }) {
    final space = context.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            space.space4,
            space.space4,
            beside ? space.space2 : space.space4,
            space.space3,
          ),
          child: Row(
            children: [
              if (search == null)
                Expanded(child: heading)
              else ...[
                SizedBox(width: _listWidth - space.space4, child: heading),
                Expanded(child: search),
              ],
              if (!context.isMobile)
                if (action case final action?) ...[
                  SizedBox(width: space.space3),
                  action,
                ],
            ],
          ),
        ),
        Expanded(child: child),
        if (context.isMobile)
          if (action case final action?)
            Padding(padding: EdgeInsets.all(space.space4), child: action),
      ],
    );
  }

  Widget _nothing(BuildContext context) => Padding(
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
  );

  Widget _list(
    BuildContext context, {
    required List<ReviewLine> lines,
    required ReviewLine? chosen,
    required GlobalKey<SliverReviewOutlineState> outline,
    required bool tellsNothing,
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
          if (lines.isEmpty && tellsNothing)
            SliverToBoxAdapter(child: _nothing(context)),
          ...below,
        ],
      ),
    ],
  );
}

/// Narrows the list, and goes through it without leaving the text.
class _Search extends StatelessWidget {
  const _Search({
    required this.query,
    required this.onStep,
    required this.onUse,
    required this.useLabel,
  });

  final TextEditingController query;

  /// Null while there is nothing to go through.
  final ValueChanged<TraversalDirection>? onStep;
  final VoidCallback? onUse;
  final String useLabel;

  @override
  Widget build(BuildContext context) => EditorTextField(
    controller: query,
    semanticLabel: "Find a change",
    look: const FieldLook(hint: "Find a change", leading: Icon(Icons.search)),
    // On a phone its keyboard would cover half of the list.
    autofocus: !context.isMobile,
    keys: FieldKeys(
      typing: [
        if (onStep case final onStep?)
          ActionShortcut.direction(
            command: SearchCommands.highlightResult,
            label: "Go through",
            priority: 90,
            onDirection: (_, direction) => onStep(direction),
          ),
        if (onUse case final onUse?)
          ActionShortcut(
            command: SearchCommands.useResult,
            label: useLabel,
            priority: 80,
            onInvoke: (_) => onUse(),
          ),
      ],
    ),
  );
}

/// The place of the differences, a little deeper than the list.
class _DetailSheet extends StatelessWidget {
  const _DetailSheet({required this.child, this.alone = false});

  final Widget child;

  /// Whether the list is not beside it.
  final bool alone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: alone ? context.spacing.space2 : 0,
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
          child: SizedBox.expand(child: child),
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
