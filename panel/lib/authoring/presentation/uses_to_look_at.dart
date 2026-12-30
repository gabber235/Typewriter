import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Which uses of a book need a look once the unsaved changes here are applied.
/// It shows nothing while there are none.
final class UsesToLookAt extends StatelessWidget {
  const UsesToLookAt({
    required this.before,
    required this.after,
    required this.book,
    super.key,
  });

  final AuthoringDocument before;
  final AuthoringDocument after;
  final skir.ResourceId book;

  @override
  Widget build(BuildContext context) {
    final uses = before.usesToLookAt(after, of: [book]);
    if (uses.isEmpty) return const SizedBox.shrink();
    return DeletionLossesList(
      losses: DeletionLosses(links: const [], formulas: const [], uses: uses),
    );
  }
}
