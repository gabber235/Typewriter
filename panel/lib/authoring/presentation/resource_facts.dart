import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What helps to choose between cards: how much is in one, what is wrong in it
/// and when a person last had it open.
class ResourceFacts extends ConsumerWidget {
  const ResourceFacts({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return const SizedBox.shrink();
    final owned = document.ownedBy(resource);
    final inside = {resource, ...owned};
    final problems =
        ref
            .watch(resourceIssuesProvider(scope))
            .value
            ?.findings
            .where(
              (it) => it.locations.any((at) => inside.contains(at.resource)),
            )
            .length ??
        0;
    final opened = document.openedAt(resource, {
      for (final place in ref.watch(recentPlacesProvider(scope)))
        place.resource: place.at,
    });
    final pages = OutlineShape.of(document, resource) == null
        ? null
        : switch (owned.length) {
            0 => "No pages yet",
            1 => "1 page",
            final count => "$count pages",
          };
    final wrong = switch (problems) {
      0 => null,
      1 => "1 problem",
      final count => "$count problems",
    };
    final last = wrong != null || opened == null
        ? null
        : "Opened ${opened.describeRelativeTo(now: clock.now()).natural.toLowerCase()}";
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: context.colors.contentSecondary);
    // The card keeps the name of what it shows; this only adds to it.
    return Semantics(
      value: [?pages, ?wrong, ?last].join(", "),
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (fact, color) in [
            (pages, null),
            (wrong, Theme.of(context).colorScheme.error),
            (last, null),
          ])
            if (fact != null)
              Text(
                fact,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: color),
              ),
        ],
      ),
    );
  }
}

extension ResourceFactsOfDocument on AuthoringDocument {
  /// What belongs to [resource], such as the pages of a book.
  List<skir.ResourceId> ownedBy(skir.ResourceId resource) => [
    ...?relations.children[resource],
  ];

  /// When a person last had [resource] or something in it open.
  DateTime? openedAt(
    skir.ResourceId resource,
    Map<skir.ResourceId, DateTime> recent,
  ) => [
    resource,
    ...ownedBy(resource),
  ].map((id) => recent[id]).nonNulls.maxOrNull;
}
