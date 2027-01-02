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

/// A field that reads [label]: its [title], what stands at the end of that line,
/// and [child] below it or, when that is short, beside it.
class _LabeledField extends HookWidget {
  const _LabeledField({
    required this.label,
    required this.title,
    required this.target,
    required this.child,
    this.about,
    this.trailing,
    this.beside,
  });

  final String? label;

  /// Null for a field that something around it already names.
  final Widget? title;

  /// What the field is for.
  final String? about;

  /// The value of the field, for the actions that belong to it.
  final PortableDiagnosticTarget target;
  final Widget? trailing;

  /// How wide [child] is beside the title. Without it, it always goes below.
  final double Function(BuildContext context)? beside;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final label = this.label?.trim() ?? "";
    final ends = _useLabelEnds(title == null ? null : label);
    Widget apart(Widget end) => Padding(
      padding: EdgeInsetsDirectional.only(start: context.spacing.space1),
      child: end,
    );
    final name = title;
    final around = _PortableHeaderTitle._useAbout(
      name == null ? this.about?.nullIfEmpty : null,
    );
    // The title around it tells it for a field that has no name of its own.
    final about = name == null && around ? null : this.about?.nullIfEmpty;
    return ExplainsByKey(
      explains: about != null,
      child: TitledControl(
        title: about == null || name == null
            ? name
            : Explained(about: about, name: name),
        end: title == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (trailing case final trailing?) apart(trailing),
                  if (label.isNotEmpty) _ActionsOfField(target),
                  ...ends.map(apart),
                ],
              ),
        beside: beside?.call(context),
        control: about == null || name != null
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The line with its name has the mark, wherever that is.
                  _OfferedActions(
                    target: target,
                    child: Explained(about: about),
                  ),
                  child,
                ],
              ),
      ),
    );
  }
}

/// The width of a control beside its label: [width], or more where a person
/// reads larger text.
double Function(BuildContext context) _wide(double width) =>
    (context) => MediaQuery.textScalerOf(context).scale(width);
