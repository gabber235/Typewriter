import "package:typewriter_panel/typewriter_panel.dart";

/// What the page is about, in one line a new person can start with.
const servicesSummary =
    "A realm keeps your content, engines play it for your players, and hosts "
    "are the servers they run on.";

/// The words of the page. Each one shows its mark, which is the same on the
/// cards, and tells what it means when a person comes to it.
class ServicesLegend extends StatelessWidget {
  const ServicesLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space1,
    runSpacing: context.spacing.space1,
    children: [for (final kind in ServiceKind.values) _Word(kind)],
  );
}

class _Word extends HookWidget {
  const _Word(this.kind);

  final ServiceKind kind;

  @override
  Widget build(BuildContext context) {
    final explanation = useMemoized(GlobalKey<RawTooltipState>.new);
    void explain() => explanation.currentState?.ensureTooltipVisible();
    return Tooltip(
      state: explanation,
      message: kind.explanation,
      excludeFromSemantics: true,
      look: const TooltipLook(below: true, stays: Duration(seconds: 6)),
      child: Pressable(
        label: "${kind.label}: ${kind.explanation}",
        onPressed: explain,
        onFocusChange: (focused) {
          if (focused) explain();
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            context.spacing.space1,
            context.spacing.space1,
            context.spacing.space2,
            context.spacing.space1,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              ServiceKindMark(kind, size: 20),
              Text(
                kind.label,
                style: context.theme.textTheme.labelSmall?.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stands above cards that belong to no realm and tells why they are there.
class ServicesCaption extends StatelessWidget {
  const ServicesCaption(this.kind, {super.key});

  final ServicesGroupKind kind;

  @override
  Widget build(BuildContext context) {
    final (title, detail) = switch (kind) {
      ServicesGroupKind.realm => ("", ""),
      ServicesGroupKind.idle => (
        "Not used yet",
        "Select one to choose what it runs.",
      ),
      ServicesGroupKind.other => (
        "Other services",
        "Programs that only connect, such as a bot.",
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 1, style: context.theme.textTheme.titleSmall),
        Text(
          detail,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.theme.textTheme.bodySmall?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
      ],
    );
  }
}
