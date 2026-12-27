import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where content would be, when there is none: what is going on, and
/// what a person can do about it.
///
/// In a large place it takes the room to be read. In a small one, such as a
/// list inside something else or a phone, it stays small.
/// [behind] draws the shapes of the content around it, so an empty list still
/// looks like the list it will become, and nothing jumps when loading ends with
/// nothing.
class StandIn extends StatelessWidget {
  const StandIn({
    required this.title,
    this.figure,
    this.text,
    this.more,
    this.behind,
    this.actions = const [],
    super.key,
  });

  final String title;

  /// Stands above the [title] in a place that has the height for it.
  final Widget? figure;

  /// Explains the [title], or tells what fills this place.
  final String? text;

  /// Stands between the words and the [actions].
  final Widget? more;

  /// The real content, filled with something made up.
  final Widget? behind;

  /// The first one gets a person out of here.
  final List<Widget> actions;

  /// Whether a place has the room for the large form.
  static bool isRoomy(BoxConstraints place) =>
      place.hasBoundedWidth &&
      place.hasBoundedHeight &&
      place.maxWidth >= 560 &&
      place.maxHeight >= 420;

  /// How wide the [figure] is, and the height a place needs for it.
  static const figureWidth = 250.0;
  static const _figureNeeds = 640.0;

  @override
  Widget build(BuildContext context) => PlaceBuilder(
    builder: (context, place) {
      final roomy = isRoomy(place);
      final message = _Message(
        this,
        roomy: roomy,
        figure: roomy && place.maxHeight >= _figureNeeds ? figure : null,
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
              child: behind == null ? message : ClearPatch(child: message),
            ),
          ),
        ],
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message(this.content, {required this.roomy, required this.figure});

  final Widget? figure;
  final StandIn content;
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final StandIn(:title, :text, :more, :actions) = content;
    final spacing = context.spacing;
    final texts = Theme.of(context).textTheme;
    return Padding(
      padding: roomy
          ? EdgeInsets.symmetric(
              horizontal: spacing.space8,
              vertical: spacing.space6,
            )
          : EdgeInsets.zero,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: roomy ? 440 : 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (figure case final figure?) ...[
              SizedBox(width: StandIn.figureWidth, child: figure),
              SizedBox(height: spacing.space2),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: roomy ? texts.titleLarge : texts.titleMedium,
            ),
            if (text != null) ...[
              if (roomy) SizedBox(height: spacing.space2),
              Text(
                text,
                textAlign: TextAlign.center,
                maxLines: roomy ? null : 3,
                overflow: roomy ? null : TextOverflow.ellipsis,
                style: (roomy ? texts.bodyMedium : texts.bodySmall)?.copyWith(
                  color: Surface.secondaryForegroundOf(context),
                ),
              ),
            ],
            if (more != null) ...[
              SizedBox(height: roomy ? spacing.space4 : spacing.space2),
              more,
            ],
            if (actions.isNotEmpty) ...[
              SizedBox(height: roomy ? spacing.space6 : spacing.space2),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: roomy ? spacing.space2 : spacing.space1,
                runSpacing: spacing.space1,
                children: actions,
              ),
            ],
          ],
        ),
      ),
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
