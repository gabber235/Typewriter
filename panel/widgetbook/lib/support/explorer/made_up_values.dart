import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// Leaves what is wrong with [resources] out of the count of problems in the
/// app bar. Nobody filled those values in, so their empty fields say nothing
/// about the content. Their own forms still show what they miss.
Trait problemsLeaveOut(Set<skir.ResourceId> resources) =>
    _ProblemsLeaveOut(resources);

final class _ProblemsLeaveOut extends Trait {
  const _ProblemsLeaveOut(this.resources);

  final Set<skir.ResourceId> resources;

  @override
  Slot get slot => const Slot("counted problems");

  @override
  String get description => "problemsLeaveOut(${resources.length})";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    realmChangesProvider.overrideWith((ref, scope) {
      final changes = realmChanges(ref, scope);
      return changes.copyWith(
        issues: [
          for (final issue in changes.issues)
            if (!resources.contains(issue.primary?.resource)) issue,
        ],
      );
    }),
  );
}
