import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Chooses with the values of which use the page [page] shows its book. It
/// shows nothing on a page of a book without uses.
final class ViewAsChoice extends ConsumerWidget {
  const ViewAsChoice({required this.document, required this.page, super.key});

  final AuthoringDocument document;
  final skir.ResourceId page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = document.relations.ownerOf(page);
    final uses = book == null
        ? const <skir.ResourceId>[]
        : document.usesOf(book);
    final scope = ref.watch(selectedAuthoringScopeProvider);
    if (scope == null || book == null || uses.isEmpty) {
      return const SizedBox.shrink();
    }
    final viewed = ref.watch(viewedUsesProvider(scope))[book];
    return Row(
      spacing: context.spacing.space2,
      children: [
        const ExcludeSemantics(child: SectionTitle(title: "View as")),
        Expanded(
          child: Dropdown<skir.ResourceId>(
            semanticLabel: "View as",
            // The book itself stands for its own values.
            selected: uses.contains(viewed) ? viewed : book,
            choices: [
              Choice(value: book, label: "The book itself"),
              for (final use in uses)
                Choice(value: use, label: document.nameOf(use)),
            ],
            onSelected: (use) => ref
                .read(viewedUsesProvider(scope).notifier)
                .view(book, use == book ? null : use),
          ),
        ),
      ],
    );
  }
}
