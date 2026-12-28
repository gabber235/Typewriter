import "package:typewriter_panel/typewriter_panel.dart";

/// Establishes the title and explanatory context for a page or route.
///
/// The title and subtext are supplied by the caller, while default spacing and
/// typography follow the panel's responsive theme. Pass [padding] only when
/// the parent owns the page's inset; otherwise the component chooses an inset
/// for the current screen class.
class PageHeading extends StatelessWidget {
  const PageHeading({
    required this.title,
    this.subtext,
    this.padding,
    super.key,
  });

  final String title;

  /// Tells something the page does not show by itself. An empty one keeps its
  /// place while the page does not know yet.
  final String? subtext;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final paddingValue = context.responsive(
      mobile: 16.0,
      tablet: 24.0,
      desktop: 32.0,
    );

    return Rises(
      child: Padding(
        padding:
            padding ??
            EdgeInsets.fromLTRB(
              paddingValue,
              paddingValue,
              paddingValue,
              context.spacing.space5,
            ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.start,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  letterSpacing: -1,
                  fontSize: context.responsive(
                    mobile: 24,
                    tablet: 26,
                    desktop: 28,
                  ),
                ),
              ),
            ),
            if (subtext case final subtext?)
              Padding(
                padding: const EdgeInsets.only(top: 6.0),
                child: Text(
                  subtext,
                  textAlign: TextAlign.start,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
