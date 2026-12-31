import "package:typewriter_panel/typewriter_panel.dart";

/// Establishes the title and explanatory context for a page or route.
///
/// Its lines may wrap, change or come and go, also while the page itself
/// changes its width: words never flash and what stands below glides along. It
/// comes in with the page.
/// Default spacing and typography follow the panel's responsive theme. Pass
/// [padding] only when the parent owns the page's inset; otherwise the
/// component chooses an inset for the current screen class.
class PageHeading extends StatelessWidget {
  const PageHeading({
    required this.title,
    this.subtext,
    this.trailing,
    this.below,
    this.padding,
    super.key,
  });

  final String title;

  /// Tells something the page does not show by itself. An empty one keeps its
  /// place while the page does not know yet.
  final String? subtext;

  /// Stands beside the title, where it takes no line of its own.
  final Widget? trailing;

  /// Belongs to the heading and stands below its words, such as what the page
  /// has to teach.
  final Widget? below;
  final EdgeInsets? padding;

  /// How far the text of a page stands from its edge.
  static double inset(BuildContext context) =>
      context.responsive(mobile: 16.0, tablet: 24.0, desktop: 32.0);

  @override
  Widget build(BuildContext context) {
    final side = inset(context);
    final texts = Theme.of(context).textTheme;
    return Rises(
      child: Padding(
        padding:
            padding ??
            EdgeInsets.fromLTRB(side, side, side, context.spacing.space5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              spacing: context.spacing.space3,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: GlidingText(
                      title,
                      style: texts.headlineMedium?.copyWith(
                        letterSpacing: -1,
                        fontSize: context.responsive(
                          mobile: 24,
                          tablet: 26,
                          desktop: 28,
                        ),
                      ),
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            if (subtext case final subtext?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: GlidingText(
                  subtext,
                  style: texts.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (below case final below?)
              Padding(
                padding: EdgeInsets.only(top: context.spacing.space3),
                child: below,
              ),
          ],
        ),
      ),
    );
  }
}
