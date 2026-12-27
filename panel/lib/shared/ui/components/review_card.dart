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

  final ReviewHeading heading;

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
                sliver: SliverStaggerScope(
                  sliver: SliverMainAxisGroup(slivers: slivers),
                ),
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
            : Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                  vertical: context.spacing.space1,
                ),
                child: Text(
                  title,
                  style: context.theme.textTheme.labelMedium?.copyWith(
                    color: context.colors.contentSecondary,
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

/// One thing in a [ReviewSection]. With [onPressed] it leads to it.
class ReviewRow extends StatelessWidget {
  const ReviewRow({
    required this.icon,
    required this.title,
    this.detail,
    this.trailing,
    this.below,
    this.onPressed,
    super.key,
  });

  final Widget icon;
  final String title;
  final String? detail;
  final Widget? trailing;

  /// What a person can do about it, in line with the text.
  final Widget? below;
  final VoidCallback? onPressed;

  static const _icon = 20.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final face = Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: Row(
        crossAxisAlignment: detail == null && below == null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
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
                    style: texts.bodySmall?.copyWith(
                      color: context.colors.contentSecondary,
                    ),
                  ),
                ?below,
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            SizedBox(width: context.spacing.space3),
            trailing,
          ],
        ],
      ),
    );
    if (onPressed == null) return face;
    return Pressable(
      radius: context.shapes.medium,
      onPressed: onPressed,
      child: face,
    );
  }
}
