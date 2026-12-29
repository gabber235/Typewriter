import "package:typewriter_panel/typewriter_panel.dart";

/// The most of the query box the filters take before they scroll.
const _mostWidth = 0.62;

/// Below this width of the query box the icon alone says which filter it is.
const _roomForNames = 480.0;

/// What stands before the text field: the finished filters, and the name of
/// the filter that is being filled in.
///
/// While a filter is filled in, the field holds its value, so the words of the
/// query stand here in the place they had.
class PaletteTokens extends HookWidget {
  const PaletteTokens({
    required this.session,
    required this.width,
    required this.text,
    super.key,
  });

  final PaletteSession session;

  /// The width of the query box.
  final double width;
  final TextStyle? text;

  @override
  Widget build(BuildContext context) {
    final applied = session.applied;
    final draft = session.draft;
    final words = draft == null ? "" : session.step.query.words.trim();
    // The filters on screen, with the ones that are on their way out. A search
    // that comes up shows its filters at once.
    final step = session.step;
    final shown = useRef<(PaletteStep<dynamic>, List<SearchFilter>)?>(null);
    final gone = useState(0);
    final before = shown.value;
    final moves =
        before != null &&
        identical(before.$1, step) &&
        !MediaQuery.disableAnimationsOf(context);
    final filters = moves ? _withLeaving(before.$2, applied) : applied;
    shown.value = (step, filters);
    if (filters.isEmpty && draft == null) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width * _mostWidth),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // The filter that was added last is the one in sight.
        reverse: true,
        child: Row(
          children: [
            for (final filter in filters)
              _Coming(
                key: ValueKey((filter.definition.id, filter.value.text)),
                moves: moves,
                stays: applied.contains(filter),
                onGone: () {
                  shown.value = (
                    step,
                    [...filters.where((other) => other != filter)],
                  );
                  gone.value++;
                },
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PaletteFilterToken(
                    filter: filter,
                    text: text,
                    last: filter == applied.lastOrNull && draft == null,
                    named: width >= _roomForNames,
                    onRemove: () => session.removeFilter(filter),
                  ),
                ),
              ),
            if (words.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space1,
                ),
                child: Text(words, style: text),
              ),
            if (draft != null)
              Padding(
                padding: EdgeInsets.only(left: context.spacing.space1),
                child: _FilterName(definition: draft.definition, text: text),
              ),
          ],
        ),
      ),
    );
  }
}

/// The [now] filters, with the [before] ones that left still in their place.
List<SearchFilter> _withLeaving(
  List<SearchFilter> before,
  List<SearchFilter> now,
) {
  final all = [...now];
  for (final (index, filter) in before.indexed) {
    if (!now.contains(filter)) all.insert(min(index, all.length), filter);
  }
  return all;
}

/// Makes room for [child] when it comes and gives it back when it goes,
/// instead of pushing the text aside at once.
class _Coming extends HookWidget {
  const _Coming({
    required this.moves,
    required this.stays,
    required this.onGone,
    required this.child,
    super.key,
  });

  /// Whether it comes in, instead of being there from the start.
  final bool moves;
  final bool stays;
  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = useAnimationController(
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 160),
      initialValue: moves ? 0 : 1,
    );
    useEffect(() {
      if (stays) {
        unawaited(room.forward());
      } else {
        unawaited(
          room.reverse().then((_) {
            if (context.mounted) onGone();
          }),
        );
      }
      return null;
    }, [room, stays]);
    final eased = useMemoized(
      () => CurvedAnimation(
        parent: room,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      [room],
    );
    useEffect(() => eased.dispose, [eased]);
    return IgnorePointer(
      ignoring: !stays,
      child: ExcludeFocus(
        excluding: !stays,
        child: ExcludeSemantics(
          excluding: !stays,
          child: SizeTransition(
            axis: Axis.horizontal,
            alignment: Alignment.centerLeft,
            sizeFactor: eased,
            child: FadeTransition(opacity: eased, child: child),
          ),
        ),
      ),
    );
  }
}

/// A finished filter in the query. Pressing it takes it out.
///
/// It reads as the words that were typed, in the place they had, so finishing
/// a filter only settles the text.
class PaletteFilterToken extends StatelessWidget {
  const PaletteFilterToken({
    required this.filter,
    required this.onRemove,
    required this.text,
    this.last = false,
    this.named = true,
    super.key,
  });

  final SearchFilter filter;
  final VoidCallback onRemove;

  /// How the words of the query look.
  final TextStyle? text;

  /// Whether the text field comes right behind it, so its key takes it out.
  final bool last;

  /// Whether the name of the filter stands before its value.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final SearchFilter(:definition, :value) = filter;
    final onOrOff = definition.value.onlyValue != null;
    return Tooltip(
      message: "Remove filter",
      command: last ? SearchCommands.removeFilter : null,
      excludeFromSemantics: true,
      child: Pressable(
        label: onOrOff
            ? "Remove ${definition.label}"
            : "Remove ${definition.label}: ${value.text}",
        radius: 8,
        color: colors.contentSecondary,
        onPressed: onRemove,
        child: Padding(
          padding: EdgeInsets.only(left: context.spacing.space1, right: 5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 28),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                _FilterName(definition: definition, text: text, named: named),
                if (!onOrOff)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      value.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text?.copyWith(color: colors.contentPrimary),
                    ),
                  ),
                const Icon(Icons.close_rounded, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a filter in the query, the same while its value is typed and
/// after.
class _FilterName extends StatelessWidget {
  const _FilterName({
    required this.definition,
    required this.text,
    this.named = true,
  });

  final KeyValueSelectorDefinition definition;
  final TextStyle? text;
  final bool named;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentInfo;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Icones.value(definition.shownIcon, size: 16, color: color),
        if (named)
          Text(
            definition.value.onlyValue == null
                ? "${definition.label}:"
                : definition.label,
            style: text?.copyWith(
              color: color,
              fontVariations: const [FontVariation.weight(600)],
            ),
          ),
      ],
    );
  }
}

/// Shows the letters that are [missing] behind [typed], with the key that adds
/// them, over a field with the same [style] whose text starts at [inset].
///
/// Pressing the key does the same as the real one, and the field keeps the
/// keyboard.
class PaletteCompletionHint extends StatelessWidget {
  const PaletteCompletionHint({
    required this.typed,
    required this.missing,
    required this.style,
    required this.inset,
    required this.label,
    required this.onComplete,
    super.key,
  });

  final String typed;
  final String missing;
  final TextStyle? style;
  final double inset;

  /// What completing it does.
  final String label;
  final VoidCallback onComplete;

  /// The room for the key and the gap before it.
  static const _keyRoom = 52.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final quiet = context.colors.contentSecondary;
      final hint = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: typed,
              style: style?.copyWith(color: quiet.withValues(alpha: 0)),
            ),
            TextSpan(
              text: missing,
              style: style?.copyWith(color: quiet.withValues(alpha: 0.75)),
            ),
          ],
        ),
        style: style,
        maxLines: 1,
        softWrap: false,
      );
      // A long text scrolls in the field, and the hint would miss its end.
      final painter = TextPainter(
        text: TextSpan(
          text: "$typed$missing",
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final needed = painter.width + 2 * inset + _keyRoom;
      painter.dispose();
      if (needed > constraints.maxWidth) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Row(
          spacing: context.spacing.space2,
          children: [
            IgnorePointer(child: ExcludeSemantics(child: hint)),
            // Part of the field, so a click on it is not one outside.
            TextFieldTapRegion(
              child: ExcludeFocus(
                child: Pressable(
                  label: label,
                  tooltip: label,
                  radius: 6,
                  onPressed: onComplete,
                  child: const CommandKeysDisplay(
                    SearchCommands.completeFilter,
                    size: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
