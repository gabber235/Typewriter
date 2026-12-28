import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The lines of a review, of which only those in view are built.
///
/// A place that opens or closes makes room for its lines, so what is below it
/// moves instead of jumping.
class SliverReviewOutline extends StatefulWidget {
  const SliverReviewOutline({
    required this.lines,
    required this.review,
    required this.chosen,
    required this.onChosen,
    required this.onFolded,
    super.key,
  });

  final List<ReviewLine> lines;
  final RealmReview review;
  final Object? chosen;
  final ValueChanged<ReviewLine> onChosen;
  final ValueChanged<ReviewPlaceLine> onFolded;

  @override
  State<SliverReviewOutline> createState() => SliverReviewOutlineState();
}

class SliverReviewOutlineState extends State<SliverReviewOutline>
    with SingleTickerProviderStateMixin {
  late final _fold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  )..addStatusListener(_folded);

  /// What shows now. While a place closes, its lines are still in here.
  late List<ReviewLine> _lines = widget.lines;

  /// The lines that come or go.
  int _from = 0;
  int _to = 0;

  @override
  void didUpdateWidget(SliverReviewOutline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(_idsOf(oldWidget.lines), _idsOf(widget.lines))) {
      if (!_fold.isAnimating) _lines = widget.lines;
      return;
    }
    final before = oldWidget.lines;
    final now = widget.lines;
    final opens = now.length > before.length;
    final (longer, shorter) = opens ? (now, before) : (before, now);
    final more = longer.length - shorter.length;
    var from = 0;
    while (from < shorter.length && shorter[from].id == longer[from].id) {
      from++;
    }
    final folds =
        more > 0 &&
        oldWidget.review == widget.review &&
        listEquals(
          _idsOf(longer.skip(from + more)),
          _idsOf(shorter.skip(from)),
        );
    if (!folds || MediaQuery.disableAnimationsOf(context)) {
      _fold.value = 1;
      _lines = now;
      _from = _to = 0;
      return;
    }
    _lines = longer;
    _from = from;
    _to = from + more;
    unawaited(opens ? _fold.forward(from: 0) : _fold.reverse(from: 1));
  }

  static List<Object?> _idsOf(Iterable<ReviewLine> lines) => [
    for (final line in lines) line.id,
  ];

  void _folded(AnimationStatus status) {
    if (status.isAnimating) return;
    setState(() {
      _lines = widget.lines;
      _from = _to = 0;
    });
  }

  @override
  void dispose() {
    _fold.dispose();
    super.dispose();
  }

  double _heightOf(ReviewLine line) =>
      MediaQuery.textScalerOf(context).scale(1).clamp(1, 3) *
      switch (line) {
        ReviewHeadingLine() => 36,
        ReviewGapLine() => 28,
        ReviewPlaceLine(:final depth) => depth == 0 ? 40 : 32,
        ReviewedLine(:final reviewed) => reviewed.findings.isEmpty ? 32 : 48,
      };

  /// Brings the line called [id] into view, with some of what is around it.
  void reveal(Object id) {
    final sliver = context.findRenderObject();
    final position = Scrollable.maybeOf(context)?.position;
    if (sliver is! RenderSliver || position == null) return;
    var top = sliver.constraints.precedingScrollExtent;
    for (final line in widget.lines) {
      final height = _heightOf(line);
      if (line.id != id) {
        top += height;
        continue;
      }
      const around = 48.0;
      final to = position.pixels.clamp(
        min(
          top + height + around - position.viewportDimension,
          max(0.0, top - around),
        ),
        max(0.0, top - around),
      );
      // Holding a key goes faster than any motion could follow.
      position.jumpTo(
        to.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble(),
      );
      return;
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _fold,
    builder: (context, _) {
      final shown = Curves.easeInOutCubic.transform(_fold.value);
      bool moves(int index) => index >= _from && index < _to;
      return SliverVariedExtentList.builder(
        itemCount: _lines.length,
        itemExtentBuilder: (index, _) => index >= _lines.length
            ? null
            : _heightOf(_lines[index]) * (moves(index) ? shown : 1),
        itemBuilder: (context, index) {
          final line = _lines[index];
          final row = _OutlineRow(
            key: ValueKey(
              line.id ??
                  (line is ReviewHeadingLine ? line.title : line.runtimeType),
            ),
            line: line,
            review: widget.review,
            chosen: line.id != null && line.id == widget.chosen,
            onChosen: () => widget.onChosen(line),
            onFolded: line is ReviewPlaceLine
                ? () => widget.onFolded(line)
                : null,
          );
          if (!moves(index)) return row;
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: _heightOf(line),
              maxHeight: _heightOf(line),
              child: Opacity(opacity: shown, child: row),
            ),
          );
        },
      );
    },
  );
}

class _OutlineRow extends StatelessWidget {
  const _OutlineRow({
    required this.line,
    required this.review,
    required this.chosen,
    required this.onChosen,
    required this.onFolded,
    super.key,
  });

  final ReviewLine line;
  final RealmReview review;
  final bool chosen;
  final VoidCallback onChosen;
  final VoidCallback? onFolded;

  static const _icon = 18.0;

  @override
  Widget build(BuildContext context) => switch (line) {
    ReviewHeadingLine(:final title, :final severe) => _Concern(
      first: true,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
        child: Row(
          spacing: context.spacing.space2,
          children: [
            Icon(
              severe
                  ? Icons.error_outline_rounded
                  : Icons.warning_amber_rounded,
              size: _icon,
              color: severe ? context.colors.danger : context.colors.warning,
            ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.theme.textTheme.labelMedium?.copyWith(
                  color: severe
                      ? context.colors.contentDanger
                      : context.colors.contentWarning,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    ReviewGapLine() => const SizedBox.shrink(),
    final ReviewPlaceLine line => _pressable(
      context,
      depth: line.depth,
      leading: _FoldArrow(open: line.open, onPressed: onFolded!),
      icon: line.place == null ? null : review.appearanceOf(line.place!)?.icon,
      title: line.place == null ? "Not in a book" : review.labelOf(line.place!),
      strong: line.depth == 0,
      trailing: line.depth == 0
          ? ReviewTally(line.resources)
          : _count(context, line.resources.length, "change"),
    ),
    final ReviewedLine line
        when line.reviewed.findings.isNotEmpty || line.reviewed.isBroken =>
      _Concern(
        last: line.last,
        child: _pressable(
          context,
          depth: 0,
          icon: review.appearanceOf(line.reviewed.id)?.icon,
          title: review.labelOf(line.reviewed.id),
          detail: line.reviewed.findings.firstOrNull?.message,
          // The heading says what they have in common.
          trailing: const SizedBox.shrink(),
        ),
      ),
    final ReviewedLine line => _pressable(
      context,
      depth: line.depth,
      // Its icon stands below that of the place it is in.
      leading: line.depth == 0 ? null : const SizedBox(width: _FoldArrow.width),
      icon: review.appearanceOf(line.reviewed.id)?.icon,
      title: review.labelOf(line.reviewed.id),
      trailing: _mark(context, line.reviewed),
    ),
  };

  /// The fewest changed fields worth telling: most resources have one or two.
  static const _many = 10;

  Widget _mark(BuildContext context, ReviewedResource reviewed) {
    if (reviewed.kind != ReviewedKind.changed) return ReviewedWord(reviewed);
    final count = review.differencesOf(reviewed).length;
    return count < _many
        ? const SizedBox.shrink()
        : _count(context, count, "field");
  }

  Widget _count(BuildContext context, int count, String what) => Text(
    "$count",
    semanticsLabel: "$count ${count == 1 ? what : "${what}s"}",
    style: context.theme.textTheme.labelSmall?.copyWith(
      color: context.colors.contentSecondary,
    ),
  );

  Widget _pressable(
    BuildContext context, {
    required int depth,
    required skir.Icon? icon,
    required String title,
    required Widget trailing,
    Widget? leading,
    String? detail,
    bool strong = false,
  }) {
    final texts = context.theme.textTheme;
    final colors = context.colors;
    return ExcludeFocus(
      child: Pressable(
        radius: context.shapes.medium,
        selected: chosen,
        fill: chosen ? GlidingSelection.colorOf(context) : null,
        onPressed: onChosen,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: context.spacing.space2 + depth * 18,
            end: context.spacing.space2,
          ),
          child: Row(
            children: [
              ?leading,
              ResourceIcon(
                icon: icon,
                size: _icon,
                color: chosen ? colors.contentBrand : colors.contentSecondary,
              ),
              SizedBox(width: context.spacing.space2),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (strong ? texts.titleSmall : texts.labelMedium)
                          ?.copyWith(color: colors.contentPrimary),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: texts.bodySmall?.copyWith(
                          color: colors.contentSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: context.spacing.space2),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// What needs a look lies deeper than the rest, all of it in one piece.
class _Concern extends StatelessWidget {
  const _Concern({required this.child, this.first = false, this.last = false});

  final Widget child;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final round = Radius.circular(context.shapes.medium);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.canvas,
        borderRadius: BorderRadius.vertical(
          top: first ? round : Radius.zero,
          bottom: last ? round : Radius.zero,
        ),
      ),
      child: child,
    );
  }
}

/// Opens and closes a place without going to it.
class _FoldArrow extends StatelessWidget {
  const _FoldArrow({required this.open, required this.onPressed});

  final bool open;
  final VoidCallback onPressed;

  static const width = 24.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: open ? "Close" : "Open",
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onPressed,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: AnimatedRotation(
          turns: open ? 0.25 : 0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeInOutCubic,
          child: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: context.colors.contentSecondary,
          ),
        ),
      ),
    ),
  );
}
