import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Domain comparison content. Actions and retention belong to the shared owner;
/// the review of a conflict is the one the editing keeps for the group.
final class RealmEditingReview extends HookWidget {
  const RealmEditingReview({
    required this.workspace,
    required this.id,
    this.onResolved,
    super.key,
  });
  final RealmEditing workspace;
  final EditGroupId id;
  final VoidCallback? onResolved;
  @override
  Widget build(BuildContext context) {
    useListenable(workspace);
    final group = workspace.state.groups[id];
    final phase = group?.phase;
    if (phase != null && phase.needsReview) {
      final reviewed =
          workspace.conflictReview(id) ?? const EditReview.reading();
      final review = reviewed.comparison;
      final reading = reviewed is EditReviewReading;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (reading)
            const Shimmer(
              label: "Loading the saved values",
              child: Bone(radius: 10, child: SizedBox(height: 96)),
            ),
          if (reviewed is EditReviewFailed)
            const Text(
              "The saved values could not be loaded. Your changes are still here.",
            ),
          if (review != null)
            AuthoringConflictComparison(
              key: ValueKey(review),
              review: review,
              enabled: !reading,
              onKeepMine: review.canKeepMine
                  ? () => workspace.resolveConflict(
                      review,
                      AuthoringConflictChoice.keepMine,
                    )
                  : null,
              onUseSaved: () => workspace.resolveConflict(
                review,
                AuthoringConflictChoice.useSaved,
              ),
              onResolved: onResolved,
            ),
          if (reviewed is EditReviewFailed)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Button(
                label: "Try again",
                strength: ButtonStrength.plain,
                onPressed: () => workspace.refreshConflictReview(id),
              ),
            ),
        ],
      );
    }
    if (group == null) return const Text("Everything is saved.");
    final proposed = phase is EditGroupResourceMissing<AuthoringDocument>
        ? phase.proposal
        : workspace.document;
    final confirmed = workspace.state.confirmed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space4,
      children: [
        for (final resource in group.resources.whereType<skir.ResourceId>())
          _ChangedResource(
            name:
                [proposed, ?confirmed, group.original]
                    .map((it) => resourceAppearanceIn(it.catalog, it, resource))
                    .nonNulls
                    .firstOrNull
                    ?.label ??
                "Something deleted",
            before: group.original.resource(resource),
            now: proposed.resource(resource),
            document: proposed,
          ),
      ],
    );
  }
}

/// What waits to be saved about one resource, field by field.
class _ChangedResource extends StatelessWidget {
  const _ChangedResource({
    required this.name,
    required this.before,
    required this.now,
    required this.document,
  });

  final String name;
  final skir.AuthoringRecord? before;
  final skir.AuthoringRecord? now;
  final AuthoringDocument document;

  @override
  Widget build(BuildContext context) {
    final quiet = context.theme.textTheme.bodyMedium?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    final changes = switch ((before, now)) {
      (final before?, final now?) => [
        for (final difference in differencesBetween(before, now))
          ToldChange(difference, document, now.configuration),
      ],
      _ => const <ToldChange>[],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        Text(name, style: context.theme.textTheme.titleSmall),
        if (before == null && now != null) Text("New", style: quiet),
        if (now == null) Text("Deleted", style: quiet),
        if (before != null && now != null && changes.isEmpty)
          Text("Only its links changed", style: quiet),
        for (final change in changes)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(change.name, style: context.theme.textTheme.labelMedium),
              if (change.before case final before?)
                Text(
                  before,
                  style: quiet?.copyWith(
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              Text(change.after ?? "Removed"),
            ],
          ),
      ],
    );
  }
}
