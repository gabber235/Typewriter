import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Every use of a book with what it fills in, so that a creator changes them
/// all from one place. It shows nothing for what no use is of.
final class UsesTable extends StatelessWidget {
  const UsesTable({
    required this.binding,
    required this.commands,
    required this.openResource,
    super.key,
  });

  /// The editing of the book the uses are of.
  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  Widget build(BuildContext context) {
    final document = binding.document;
    final uses = document.usesOf(binding.resource);
    if (uses.isEmpty) return const SizedBox.shrink();
    final filled = document.filledPerUse(binding.resource);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space3,
      children: [
        SectionTitle(title: "Uses (${uses.length})"),
        if (filled.isEmpty)
          _UseColumn(
            uses: uses,
            field: null,
            binding: binding,
            commands: commands,
            openResource: openResource,
          ),
        for (final entry in filled)
          _UseColumn(
            key: ValueKey(entry),
            uses: uses,
            field: entry,
            binding: binding,
            commands: commands,
            openResource: openResource,
          ),
      ],
    );
  }
}

/// What each of [uses] fills in for [field], or only which there are when it
/// is null.
final class _UseColumn extends HookWidget {
  const _UseColumn({
    required this.uses,
    required this.field,
    required this.binding,
    required this.commands,
    required this.openResource,
    super.key,
  });

  /// Each value is a whole editor, so a book with many uses shows the rest only
  /// when asked.
  static const _shownAtFirst = 20;

  final List<skir.ResourceId> uses;
  final skir.ResourceId? field;
  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  Widget build(BuildContext context) {
    final all = useState(false);
    final document = binding.document;
    final shown = all.value ? uses : uses.take(_shownAtFirst);
    final open = openResource;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        if (field case final field?)
          Text(
            document.nameOf(field),
            style: context.theme.textTheme.titleSmall,
          ),
        for (final use in shown) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: open == null ? null : () => open(use),
              child: Text(document.nameOf(use)),
            ),
          ),
          if (field case final field?)
            AuthoredResourceInspection(
              key: ValueKey(use),
              resource: use,
              part: editorRootPath.field("values").field(field.value),
              partName: "${document.nameOf(field)} of ${document.nameOf(use)}",
              workspace: binding.workspace,
              commands: commands,
              openResource: openResource,
            ),
        ],
        if (shown.length < uses.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => all.value = true,
              icon: const Icon(Icons.expand_more),
              label: Text("Show all ${uses.length} uses"),
            ),
          ),
      ],
    );
  }
}
