import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where content would be, when there is none: what is going on, and
/// what a person can do about it.
///
/// [behind] draws the shapes of the content as a [Ghost], so an empty list still
/// looks like the list it will become. The same shapes shimmer while it loads,
/// and nothing jumps when loading ends with nothing.
class StandIn extends StatelessWidget {
  const StandIn({
    required this.title,
    this.text,
    this.behind,
    this.more,
    this.action,
    super.key,
  });

  final String title;

  /// Explains the [title], or tells what fills this place.
  final String? text;
  final Widget? behind;

  /// Anything between the words and the [action].
  final Widget? more;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final words = Padding(
      padding: EdgeInsets.all(context.spacing.space6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, textAlign: TextAlign.center, style: texts.titleLarge),
            if (text case final text?) ...[
              SizedBox(height: context.spacing.space2),
              Text(
                text,
                textAlign: TextAlign.center,
                style: texts.bodyMedium?.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
            ],
            if (more case final more?) ...[
              SizedBox(height: context.spacing.space4),
              more,
            ],
            if (action case final action?) ...[
              SizedBox(height: context.spacing.space6),
              action,
            ],
          ],
        ),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        if (behind case final behind?)
          Positioned.fill(child: Ghost(child: behind)),
        Center(heightFactor: 1, child: SingleChildScrollView(child: words)),
      ],
    );
  }
}
