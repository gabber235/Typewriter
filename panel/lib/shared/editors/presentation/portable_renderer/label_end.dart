part of "../portable_presentation_renderer.dart";

/// Puts [end] at the end of the line with the [label] of the field in [child],
/// such as the switch between a value and a formula.
///
/// Every button of a field stands there, so they line up whatever the field
/// itself looks like, and the field keeps the full width. Where nothing in
/// [child] shows that label, as in the rows of a list, [end] stands beside its
/// first line.
class LabelEnd extends HookWidget {
  const LabelEnd({
    required this.label,
    required this.end,
    required this.child,
    super.key,
  });

  final String? label;
  final Widget end;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final taken = useMemoized(_LabelEndTakers.new);
    useEffect(() => taken.dispose, [taken]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _LabelEnds(
            ends: [
              _LabelEndOffer(label: label?.trim(), taken: taken, end: end),
              ..._LabelEnds._around(context),
            ],
            child: child,
          ),
        ),
        // Built after the field, which has said by then whether it takes it.
        _EndBeside(taken: taken, end: end),
      ],
    );
  }
}

/// An end that waits for the line with its [label].
final class _LabelEndOffer {
  const _LabelEndOffer({
    required this.label,
    required this.taken,
    required this.end,
  });

  final String? label;
  final _LabelEndTakers taken;
  final Widget end;
}

/// Counts the lines that show the end of one [LabelEnd].
class _LabelEndTakers extends ChangeNotifier {
  int _count = 0;
  bool _disposed = false;

  bool get none => _count == 0;

  void add(int change) {
    _count += change;
    // Lines come and go while the tree is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _EndBeside extends HookWidget {
  const _EndBeside({required this.taken, required this.end});

  final _LabelEndTakers taken;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    useListenable(taken);
    if (!taken.none) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(left: context.spacing.space1),
      child: FirstLine(child: end),
    );
  }
}

class _LabelEnds extends InheritedWidget {
  const _LabelEnds({required this.ends, required super.child});

  final List<_LabelEndOffer> ends;

  static List<_LabelEndOffer> _around(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LabelEnds>()?.ends ??
      const [];

  @override
  bool updateShouldNotify(_LabelEnds oldWidget) => ends != oldWidget.ends;
}

/// What stands below the line that shows [label], where that label is taken.
class _LabelEndsBelow extends StatelessWidget {
  const _LabelEndsBelow({required this.label, required this.child});

  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) => _LabelEnds(
    ends: [
      for (final offer in _LabelEnds._around(context))
        if (offer.label != label?.trim()) offer,
    ],
    child: child,
  );
}

/// What stands at the end of the line that shows [label] here. The line that
/// asks shows it, and nothing below it does.
List<Widget> _useLabelEnds(String? label) {
  final context = useContext();
  final name = label?.trim();
  final offers = [
    if (name != null && name.isNotEmpty)
      for (final offer in _LabelEnds._around(context))
        if (offer.label == name) offer,
  ];
  final taken = [for (final offer in offers) offer.taken];
  useMemoized(() {
    for (final it in taken) {
      it.add(1);
    }
  }, taken);
  useEffect(
    () => () {
      for (final it in taken) {
        it.add(-1);
      }
    },
    taken,
  );
  return [for (final offer in offers) offer.end];
}

/// The line with the [title] of a field that reads [label], and what stands at
/// its end.
class _LabelLine extends HookWidget {
  const _LabelLine({required this.label, required this.title, this.trailing});

  final String? label;
  final Widget title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ends = [?trailing, ..._useLabelEnds(label)];
    if (ends.isEmpty) {
      return Padding(padding: const EdgeInsets.only(bottom: 6), child: title);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        spacing: context.spacing.space1,
        children: [
          Expanded(child: title),
          ...ends,
        ],
      ),
    );
  }
}
