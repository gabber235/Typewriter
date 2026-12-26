import "package:typewriter_panel/typewriter_panel.dart";

const _noResults = "No results found";

/// A short message in the place of the results inside a field.
///
/// It takes only the height of its text, or [minHeight] to keep the height of
/// the results it stands in for.
class SearchInlineMessage extends StatelessWidget {
  const SearchInlineMessage({
    required this.child,
    this.minHeight = 0,
    this.delay = Duration.zero,
    super.key,
  });

  final Widget child;
  final double minHeight;

  /// How long the message waits, so one that is soon replaced never flashes.
  final Duration delay;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight),
    child: Align(
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: Surface.secondaryForegroundOf(context)),
          textAlign: TextAlign.center,
          child: child,
        ),
      ),
    ),
  ).fadeInSoftly(context, delay: delay);
}

extension InlineSearchMotion on Widget {
  /// Fades this in once, when it takes the place of other inline results.
  Widget fadeInSoftly(BuildContext context, {Duration delay = Duration.zero}) =>
      MediaQuery.disableAnimationsOf(context)
      ? this
      : animate(delay: delay).fadeIn(duration: 140.ms, curve: Curves.easeOut);
}

/// Renders the non row states of a search source snapshot.
///
/// Error summaries take precedence over the generic failure message. Any other
/// snapshot shows source guidance when present, otherwise the empty result
/// message. What stands in while results load belongs to the surface.
class SearchResultEmptyState extends StatelessWidget {
  const SearchResultEmptyState({required this.snapshot, super.key});

  final SearchSourceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    return snapshot.status == .error
        ? _ErrorState(snapshot: snapshot)
        : _GuidanceOrEmptyState(snapshot: snapshot);
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.snapshot});

  final SearchSourceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final summaries = snapshot.errorSummaries;

    final Widget child;
    if (summaries.isEmpty) {
      child = Text(
        "Search failed",
        style: textTheme.bodyMedium?.copyWith(
          color: context.colors.contentDanger,
        ),
        textAlign: TextAlign.center,
      );
    } else {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final summary in summaries)
            Padding(
              padding: EdgeInsets.symmetric(vertical: context.spacing.space1),
              child: LabeledMessage(
                label: summary.sourceLabel,
                message: summary.message,
              ),
            ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: SingleChildScrollView(child: child),
    );
  }
}

class _GuidanceOrEmptyState extends StatelessWidget {
  const _GuidanceOrEmptyState({required this.snapshot});

  final SearchSourceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final guidance = snapshot.guidance.toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (SearchResultLayout.of(context) == SearchResultLayout.inline) {
      return SearchInlineMessage(
        child: guidance.isEmpty
            ? const Text(_noResults)
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: context.spacing.space1,
                children: [
                  for (final entry in guidance)
                    LabeledMessage(
                      label: entry.title,
                      message: entry.description,
                    ),
                ],
              ),
      );
    }
    return Padding(
      padding: EdgeInsets.all(context.spacing.space4),
      child: guidance.isEmpty
          ? const EmptyScreen(title: _noResults, small: true)
          : EmptyScreen(
              small: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in guidance)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: context.spacing.space1,
                      ),
                      child: LabeledMessage(
                        label: entry.title,
                        message: entry.description,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
