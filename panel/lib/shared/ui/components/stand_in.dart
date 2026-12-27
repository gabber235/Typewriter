import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where content would be, when there is none: what is going on, and
/// what a person can do about it.
///
/// It stays small, so it fits a list inside something else on a phone.
/// [behind] draws the shapes of the content around it, so an empty list still
/// looks like the list it will become, and nothing jumps when loading ends with
/// nothing.
class StandIn extends StatelessWidget {
  const StandIn({
    required this.title,
    this.text,
    this.behind,
    this.actions = const [],
    super.key,
  });

  final String title;

  /// Explains the [title], or tells what fills this place.
  final String? text;

  /// The real content, filled with something made up.
  final Widget? behind;

  /// The first one gets a person out of here.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final words = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, textAlign: TextAlign.center, style: texts.titleMedium),
          if (text case final text?)
            Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: texts.bodySmall?.copyWith(
                color: Surface.secondaryForegroundOf(context),
              ),
            ),
          if (actions.isNotEmpty) ...[
            SizedBox(height: context.spacing.space2),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: context.spacing.space1,
              runSpacing: context.spacing.space1,
              children: actions,
            ),
          ],
        ],
      ),
    );
    return Stack(
      alignment: Alignment.center,
      // With shapes it fills the place they stand in.
      fit: behind == null ? StackFit.loose : StackFit.expand,
      children: [
        if (behind case final behind?)
          Positioned.fill(child: Ghost(child: behind)),
        Center(
          heightFactor: 1,
          child: SingleChildScrollView(
            primary: false,
            padding: EdgeInsets.all(context.spacing.space3),
            child: behind == null ? words : ClearPatch(child: words),
          ),
        ),
      ],
    );
  }
}

/// Keeps what is behind [child] away from it, softly and no further than
/// needed.
class ClearPatch extends StatelessWidget {
  const ClearPatch({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ground = Surface.colorOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ground,
        borderRadius: context.shapes.largeBorderRadius,
        boxShadow: [BoxShadow(color: ground, blurRadius: 10, spreadRadius: 6)],
      ),
      child: child,
    );
  }
}
