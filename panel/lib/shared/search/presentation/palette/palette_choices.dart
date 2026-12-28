import "package:typewriter_panel/typewriter_panel.dart";

/// One line of a short list the palette shows in the place of the results.
final class PaletteChoice {
  const PaletteChoice({
    required this.title,
    required this.verb,
    required this.onChoose,
    this.kind,
    this.detail,
    this.icon,
    this.color,
  });

  final String title;

  /// What sort of thing it is, such as "Book".
  final String? kind;
  final String? detail;
  final IconValue? icon;

  /// The color of the thing itself, instead of the one of the palette.
  final Color? color;
  final String verb;

  /// Null while it cannot be chosen.
  final VoidCallback? onChoose;

  bool matches(String words) {
    final text = "$title ${detail ?? ""}".toLowerCase();
    return words.toLowerCase().split(RegExp(r"\s+")).every(text.contains);
  }
}

/// The choices the palette shows now.
final class PaletteChoices {
  const PaletteChoices({
    required this.title,
    required this.items,
    required this.message,
    this.waiting = false,
  });

  final String title;
  final List<PaletteChoice> items;

  /// What to say when there are no [items].
  final String message;

  /// Whether the items are still being looked up.
  final bool waiting;
}

/// Shows [choices] as rows, with a mark on the one the keys apply to.
class PaletteChoiceList extends HookWidget {
  const PaletteChoiceList({
    required this.choices,
    required this.active,
    super.key,
  });

  final PaletteChoices choices;
  final int active;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final vsync = useSingleTickerProvider();
    final arrival = useAnimationController(
      vsync: useMemoized(() => SteadyTickers(vsync), [vsync]),
      duration: still ? Duration.zero : RowFade.arrival,
    );
    useEffect(() {
      unawaited(arrival.forward());
      return null;
    }, [arrival]);
    return ListView.builder(
      shrinkWrap: true,
      itemCount: choices.items.length + 1,
      itemBuilder: (context, index) => RowFade(
        animation: arrival,
        order: index,
        child: index == 0
            ? _heading(context)
            : _PaletteChoiceRow(
                choice: choices.items[index - 1],
                active: index - 1 == active,
              ),
      ),
    );
  }

  Widget _heading(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
      child: Text(
        choices.title,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.colors.contentSecondary,
          fontSize: 13,
          height: 1.3,
          fontVariations: const [FontVariation.weight(600)],
        ),
      ),
    ),
  );
}

class _PaletteChoiceRow extends StatefulWidget {
  const _PaletteChoiceRow({required this.choice, required this.active});

  final PaletteChoice choice;
  final bool active;

  @override
  State<_PaletteChoiceRow> createState() => _PaletteChoiceRowState();
}

class _PaletteChoiceRowState extends State<_PaletteChoiceRow> {
  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_PaletteChoiceRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active) _reveal();
  }

  void _reveal() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(Scrollable.ensureVisible(context, alignmentPolicy: policy));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final choice = widget.choice;
    return Padding(
      padding: EdgeInsets.fromLTRB(2, 0, 2, context.spacing.space1),
      child: SearchResultControls(
        verb: choice.onChoose == null ? null : choice.verb,
        actions: const [],
        onMore: null,
        child: SearchResultCard(
          color: choice.color ?? Theme.of(context).colorScheme.primary,
          density: SearchResultDensity.row,
          focused: widget.active,
          onTap: choice.onChoose,
          prefix: switch (choice.icon) {
            null => null,
            final icon => SearchResultIconTile(icon: Icones.value(icon)),
          },
          content: SearchResultSummary(
            name: SearchResultTitle(title: choice.title),
            kindLabel: choice.kind ?? "",
            details: [
              if (choice.detail case final detail?)
                Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
