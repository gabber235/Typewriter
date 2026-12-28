import "package:typewriter_panel/typewriter_panel.dart";

/// What opens below a [StatusButton]: where things stand in one sentence, then
/// what that is about, then the one thing to do about it.
class ReviewCard extends StatelessWidget {
  const ReviewCard({
    required this.heading,
    this.slivers = const [],
    this.action,
    super.key,
  });

  /// Usually a [ReviewHeading].
  final Widget heading;

  /// What the heading is about, usually a [ReviewSection] for each kind.
  final List<Widget> slivers;

  /// Stays in view below a long list.
  final Widget? action;

  @override
  Widget build(BuildContext context) => Surface(
    color: context.colors.surfaceRaised,
    foreground: context.colors.contentPrimary,
    secondaryForeground: context.colors.contentSecondary,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.all(context.spacing.space4),
          child: heading,
        ),
        Flexible(
          child: CustomScrollView(
            shrinkWrap: true,
            primary: false,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                ),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ],
          ),
        ),
        ElasticMessageSwitcher(
          child: action == null
              ? null
              : Padding(
                  padding: EdgeInsets.all(context.spacing.space4),
                  child: action,
                ),
        ),
      ],
    ),
  );
}

/// The sentence at the top of a [ReviewCard].
class ReviewHeading extends StatelessWidget {
  const ReviewHeading({
    required this.icon,
    required this.color,
    required this.title,
    this.detail,
    this.working = false,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String title;

  /// What it means, or what to do.
  final String? detail;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Row(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: ElasticMessageSwitcher(
            child: Icon(icon, key: ValueKey(icon), color: color, size: 22),
          ),
        ),
        SizedBox(width: context.spacing.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ButtonLabel(
                text: title,
                rippling: working,
                style: texts.titleMedium!.copyWith(
                  color: context.colors.contentPrimary,
                ),
              ),
              if (detail case final detail?)
                Text(
                  detail,
                  style: texts.bodySmall?.copyWith(
                    color: context.colors.contentSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The lines of one kind in a [ReviewCard]. Without any, it is not there.
class ReviewSection<T> extends StatelessWidget {
  const ReviewSection({
    required this.title,
    required this.items,
    required this.identity,
    required this.itemBuilder,
    super.key,
  });

  final String title;
  final List<T> items;
  final Object Function(T item) identity;
  final Widget Function(BuildContext context, T item) itemBuilder;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverAnimatedContent(
        child: items.isEmpty
            ? null
            : Rises(
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space2,
                    vertical: context.spacing.space1,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: context.theme.textTheme.labelMedium?.copyWith(
                        color: context.colors.contentSecondary,
                      ),
                    ),
                  ),
                ),
              ),
      ),
      AnimatedSliverList<T>(
        items: items,
        identity: identity,
        itemBuilder: itemBuilder,
      ),
      SliverAnimatedGap(extent: items.isEmpty ? 0 : context.spacing.space3),
    ],
  );
}

/// One thing in a [ReviewSection]. With [onPressed] it leads to it, and with
/// [unfolds] it opens in place.
class ReviewRow extends HookWidget {
  const ReviewRow({
    required this.icon,
    required this.title,
    this.detail,
    this.trailing,
    this.action,
    this.below,
    this.unfolds,
    this.onPressed,
    super.key,
  });

  final Widget icon;
  final String title;
  final String? detail;
  final Widget? trailing;

  /// The one thing to do about it, beside the row.
  final Widget? action;

  /// What a person always sees under the title, with presses of its own.
  final Widget? below;

  /// Everything else about it, shown below once a person opens the row.
  final Widget? unfolds;
  final VoidCallback? onPressed;

  static const _icon = 20.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final open = useState(false);
    final unfolds = this.unfolds;
    final opened = open.value && unfolds != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final face = Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: Row(
        children: [
          IconTheme.merge(
            data: const IconThemeData(size: _icon),
            child: icon,
          ),
          SizedBox(width: context.spacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: texts.labelLarge?.copyWith(
                    color: context.colors.contentPrimary,
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    maxLines: opened ? null : 4,
                    overflow: opened ? null : TextOverflow.ellipsis,
                    style: texts.bodySmall?.copyWith(
                      color: context.colors.contentSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            SizedBox(width: context.spacing.space3),
            trailing,
          ],
          if (unfolds != null || onPressed != null) ...[
            SizedBox(width: context.spacing.space2),
            AnimatedRotation(
              turns: opened ? 0.5 : 0,
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeInOutCubic,
              child: Icon(
                unfolds == null
                    ? Icons.arrow_outward_rounded
                    : Icons.expand_more_rounded,
                size: unfolds == null ? 16 : _icon,
                color: context.colors.contentSecondary,
              ),
            ),
          ],
        ],
      ),
    );
    final press = unfolds == null ? onPressed : () => open.value = !opened;
    final pressed = press == null
        ? face
        : Semantics(
            expanded: unfolds == null ? null : opened,
            child: Pressable(
              radius: context.shapes.medium,
              onPressed: press,
              child: face,
            ),
          );
    final row = action == null
        ? pressed
        : Row(
            children: [
              Expanded(child: pressed),
              // In line with the arrows of the rows that lead somewhere.
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: _icon + context.spacing.space2 * 2,
                ),
                child: Center(widthFactor: 1, heightFactor: 1, child: action),
              ),
            ],
          );
    // In line with the title.
    final inset = context.spacing.space2 + _icon + context.spacing.space3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (below case final below?)
          Padding(
            padding: EdgeInsets.only(
              // What it holds has room around it for its own press.
              left: inset - context.spacing.space2,
              right: context.spacing.space2,
              bottom: context.spacing.space2,
            ),
            child: below,
          ),
        ElasticMessageSwitcher(
          child: opened
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    context.spacing.space1,
                    context.spacing.space2,
                    context.spacing.space3,
                  ),
                  child: SizedBox(width: double.infinity, child: unfolds),
                )
              : null,
        ),
      ],
    );
  }
}
