import "package:typewriter_panel/typewriter_panel.dart";

/// What the page is about, in one line a new person can start with.
const servicesSummary =
    "A realm keeps your content, engines play it for your players, and hosts "
    "are the servers they run on.";

/// The words of the page. Each one shows its mark, which is the same on the
/// cards, and teaches what it means when a person comes to it.
class ServicesLegend extends StatelessWidget {
  const ServicesLegend({super.key});

  static final terms = [
    for (final kind in ServiceKind.values)
      Term(
        about: kind,
        mark: ServiceKindMark(kind, size: 20),
        label: kind.label,
        meaning: kind.meaning,
        detail: kind.detail,
      ),
  ];

  @override
  Widget build(BuildContext context) => TaughtTerms(
    terms: terms,
    picture: (context, lit) => ServicesPicture(lit: lit),
  );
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
    return Align(
      alignment: Alignment.topLeft,
      child: Clearing(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, style: context.theme.textTheme.titleSmall),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: context.colors.contentSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
