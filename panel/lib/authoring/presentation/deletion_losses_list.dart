import "package:typewriter_panel/typewriter_panel.dart";

/// What a change takes along, for its author to read before they confirm it.
class DeletionLossesList extends StatelessWidget {
  const DeletionLossesList({required this.losses, super.key});

  final DeletionLosses losses;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space3,
    children: [
      if (losses.links.isNotEmpty)
        _Losses(title: "These links go with it", places: losses.links),
      if (losses.formulas.isNotEmpty)
        _Losses(
          title: "Formulas here use its values and will not work",
          places: losses.formulas,
        ),
      if (losses.uses.isNotEmpty)
        _Losses(title: "These uses need a look", places: losses.uses),
    ],
  );
}

class _Losses extends StatelessWidget {
  const _Losses({required this.title, required this.places});

  /// How many places are worth reading before the rest is only counted.
  static const _read = 8;

  final String title;
  final List<String> places;

  @override
  Widget build(BuildContext context) {
    final more = places.length - _read;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space1,
      children: [
        Text(title, style: context.theme.textTheme.titleSmall),
        for (final place in places.take(_read)) Text(place),
        if (more > 0) Text("And $more more"),
      ],
    );
  }
}
