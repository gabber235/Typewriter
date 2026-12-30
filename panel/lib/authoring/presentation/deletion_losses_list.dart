import "package:typewriter_panel/typewriter_panel.dart";

/// What a change takes along, for its author to read before they confirm it.
class DeletionLossesList extends StatelessWidget {
  const DeletionLossesList({required this.losses, super.key});

  final DeletionLosses losses;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space3,
    children: [
      // What stops working asks for more care than what simply goes.
      if (losses.formulas.isNotEmpty)
        _Losses(
          title: "Formulas here use its values and will not work",
          icon: Icons.functions_rounded,
          color: context.colors.danger,
          places: losses.formulas,
        ),
      if (losses.links.isNotEmpty)
        _Losses(
          title: "These links go with it",
          icon: Icons.link_off_rounded,
          color: context.colors.contentSecondary,
          places: losses.links,
        ),
      if (losses.uses.isNotEmpty)
        _Losses(
          title: "These uses need a look",
          icon: Icons.auto_stories_rounded,
          color: context.colors.warning,
          places: losses.uses,
        ),
    ],
  );
}

class _Losses extends StatelessWidget {
  const _Losses({
    required this.title,
    required this.icon,
    required this.color,
    required this.places,
  });

  /// How many places are worth reading before the rest is only counted.
  static const _read = 8;

  final String title;
  final IconData icon;
  final Color color;
  final List<String> places;

  @override
  Widget build(BuildContext context) {
    final more = places.length - _read;
    final quiet = context.theme.textTheme.bodyMedium?.copyWith(
      color: context.colors.contentSecondary,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(context.shapes.medium),
      ),
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space2,
          children: [
            Icon(icon, size: 20, color: color),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.spacing.space1,
                children: [
                  Text(title, style: context.theme.textTheme.titleSmall),
                  for (final place in places.take(_read))
                    Text(place, style: quiet),
                  if (more > 0) Text("And $more more", style: quiet),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
