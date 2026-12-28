part of "../portable_presentation_renderer.dart";

/// Puts [end] at the end of the line with the label of the first field in
/// [child], such as a button that empties it.
///
/// Every button beside a field stands there, so they line up whatever the field
/// itself looks like, and the field keeps the full width. A field without a
/// label gives it a line of its own.
class LabelEnd extends StatelessWidget {
  const LabelEnd({required this.end, required this.child, super.key});

  final Widget end;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _LabelEnds(ends: [end, ..._LabelEnds.of(context)], child: child);
}

class _LabelEnds extends InheritedWidget {
  const _LabelEnds({required this.ends, required super.child});

  final List<Widget> ends;

  static List<Widget> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LabelEnds>()?.ends ??
      const [];

  @override
  bool updateShouldNotify(_LabelEnds oldWidget) => ends != oldWidget.ends;
}

/// The line with the [label] of a field, and what stands at its end.
class _LabelLine extends StatelessWidget {
  const _LabelLine({required this.label, this.trailing});

  final Widget label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ends = [?trailing, ..._LabelEnds.of(context)];
    if (ends.isEmpty) return label;
    return Row(
      spacing: context.spacing.space1,
      children: [
        Expanded(child: label),
        ...ends,
      ],
    );
  }
}
