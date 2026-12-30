import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where content would be, when there is none: what is going on, and
/// what a person can do about it.
///
/// It is as large as its place allows. In a small one, such as a list inside
/// something else, it is only a few words. In a large one, and on a phone, the
/// typewriter comes with it.
/// [behind] draws the shapes of the content around it, so an empty list still
/// looks like the list it will become, and nothing jumps when loading ends with
/// nothing.
///
/// Its parts come up one after the other. In a [StateSwitch] the typewriter of
/// what stood here before stays, and only does something else.
class StandIn extends StatelessWidget implements ArrivesInParts {
  const StandIn({
    required this.title,
    this.act = TypewriterAct.idle,
    this.text,
    this.more,
    this.behind,
    this.actions = const [],
    super.key,
  });

  final String title;

  /// What the typewriter does in a place that has room for it.
  final TypewriterAct act;

  /// Explains the [title], or tells what fills this place.
  final String? text;

  /// Stands between the words and the [actions].
  final Widget? more;

  /// The real content, filled with something made up.
  final Widget? behind;

  /// The first one gets a person out of here.
  final List<Widget> actions;

  /// Whether a place has the room for more than a few words.
  static bool isRoomy(BoxConstraints place) =>
      _StandInSize.of(place) != _StandInSize.compact;

  @override
  Widget build(BuildContext context) => PlaceBuilder(
    builder: (context, place) {
      final message = _Message(
        this,
        size: _StandInSize.of(place),
        figure: _figureIn(place),
      );
      return ClipRect(
        child: Stack(
          alignment: Alignment.center,
          // With shapes it fills the place they stand in.
          fit: behind == null ? StackFit.loose : StackFit.expand,
          children: [
            if (behind case final behind?)
              Positioned.fill(
                child: CoverShapes(child: Ghost(child: behind)),
              ),
            Center(
              heightFactor: 1,
              child: SingleChildScrollView(
                primary: false,
                // The clearing reaches further than the message.
                clipBehavior: Clip.none,
                padding: EdgeInsets.all(context.spacing.space3),
                child: message,
              ),
            ),
          ],
        ),
      );
    },
  );

  /// How large the typewriter is in [place], or null without room for it.
  Size? _figureIn(BoxConstraints place) {
    if (!isRoomy(place)) return null;
    // What the words need stays free.
    final words = 170.0 + (more == null ? 0 : 200) + (actions.isEmpty ? 0 : 60);
    final free = min(place.maxHeight * 0.5, place.maxHeight - words);
    if (free < 150) return null;
    return TypewriterCharacter.within(
      Size(place.maxWidth * (place.maxWidth < 560 ? 0.8 : 0.6), free),
      most: 400,
    );
  }
}

/// How much a place lets a message take.
enum _StandInSize {
  compact(320),
  medium(440),
  large(560);

  const _StandInSize(this.width);

  final double width;

  static _StandInSize of(BoxConstraints place) {
    if (!place.hasBoundedWidth || !place.hasBoundedHeight) return compact;
    if (place.maxWidth >= 840 && place.maxHeight >= 620) return large;
    if (place.maxWidth >= 560 && place.maxHeight >= 380) return medium;
    if (place.maxWidth >= 300 && place.maxHeight >= 480) return medium;
    return compact;
  }
}

class _Message extends StatelessWidget {
  const _Message(this.content, {required this.size, required this.figure});

  final StandIn content;
  final _StandInSize size;
  final Size? figure;

  @override
  Widget build(BuildContext context) {
    final StandIn(:title, :act, :text, :more, :behind, :actions) = content;
    final spacing = context.spacing;
    final texts = Theme.of(context).textTheme;
    final compact = size == _StandInSize.compact;
    final (titleStyle, textStyle) = switch (size) {
      _StandInSize.compact => (texts.titleMedium, texts.bodySmall),
      _StandInSize.medium => (texts.titleLarge, texts.bodyMedium),
      _StandInSize.large => (texts.headlineMedium, texts.bodyLarge),
    };
    // The words wait until the typewriter is out of their way, which may come
    // from the place it had on another screen.
    final first = figure == null ? 1 : 3;
    final message = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: size.width),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (figure case final figure?) ...[
            SizedBox.fromSize(
              size: figure,
              child: TypewriterCharacter(doing: act),
            ),
          ],
          Arriving(
            order: first,
            child: Text(title, textAlign: TextAlign.center, style: titleStyle),
          ),
          if (text != null) ...[
            if (!compact) SizedBox(height: spacing.space2),
            Arriving(
              order: first + 1,
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: compact ? 3 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: textStyle?.copyWith(
                  color: Surface.secondaryForegroundOf(context),
                ),
              ),
            ),
          ],
          if (more != null) ...[
            SizedBox(height: compact ? spacing.space2 : spacing.space5),
            Arriving(order: first + 2, child: more),
          ],
          if (actions.isNotEmpty) ...[
            SizedBox(height: compact ? spacing.space2 : spacing.space6),
            Arriving(
              order: first + 3,
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: compact ? spacing.space1 : spacing.space2,
                runSpacing: spacing.space1,
                children: actions,
              ),
            ),
          ],
        ],
      ),
    );
    return behind == null ? message : ClearPatch(child: message);
  }
}
