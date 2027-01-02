import "package:typewriter_panel/typewriter_panel.dart";

/// Everything a story compares, as [groups] below each other. They scroll where
/// they do not fit.
class StoryGroups extends StatelessWidget {
  const StoryGroups({required this.groups, this.width = 860, super.key});

  final List<StoryGroup> groups;

  /// How wide they are where there is room.
  final double width;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: width),
    child: SingleChildScrollView(
      // A shadow reaches past the edge.
      clipBehavior: Clip.none,
      padding: EdgeInsets.symmetric(vertical: context.spacing.space6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space8,
        children: groups,
      ),
    ),
  );
}

/// Things that belong together below the [title] that says what they compare.
class StoryGroup extends StatelessWidget {
  const StoryGroup(
    this.title,
    this.children, {
    this.stacked = false,
    super.key,
  });

  final String title;
  final List<Widget> children;

  /// Whether each of them takes the whole width, such as a field.
  final bool stacked;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space3,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: context.colors.contentSecondary),
      ),
      if (stacked)
        ...children
      else
        Wrap(
          spacing: context.spacing.space3,
          runSpacing: context.spacing.space3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        ),
    ],
  );
}
