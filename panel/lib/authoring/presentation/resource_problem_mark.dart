import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// How many problems are in [resource] and in what belongs to it, for a corner
/// of its card. Nothing while all is well.
class ResourceProblemMark extends ConsumerWidget {
  const ResourceProblemMark({
    required this.scope,
    required this.resource,
    super.key,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watchDocument(scope).value;
    final inside = {resource, ...?document?.ownedBy(resource)};
    final count = ref.watch(
      resourceIssuesProvider(scope).select(
        (issues) =>
            issues.value?.findings
                .where(
                  (it) =>
                      it.locations.any((at) => inside.contains(at.resource)),
                )
                .length ??
            0,
      ),
    );
    if (count == 0) return const SizedBox.shrink();
    final words = count == 1 ? "1 problem" : "$count problems";
    final fill = context.colors.danger;
    final color = fill.readableOn(fill, contrast: 4.8);
    return Tooltip(
      message: words,
      child: Semantics(
        value: words,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: fill,
            shape: const StadiumBorder(),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.spacing.space2,
              vertical: context.spacing.space1 / 2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space1,
              children: [
                Icon(Icons.warning_amber_rounded, size: 14, color: color),
                Text(
                  "$count",
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension ResourceContents on AuthoringDocument {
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
