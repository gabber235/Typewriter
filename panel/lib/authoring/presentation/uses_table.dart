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
    return Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space4,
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
      ),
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

  static const _valueWidth = 190.0;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        if (field case final field?)
          SectionTitle(title: document.nameOf(field)),
        for (final use in shown)
          switch (field) {
            null => _name(document, use),
            final field => TitledControl(
              key: ValueKey(use),
              title: _name(document, use),
              beside: _isShort(document, field) ? _valueWidth : null,
              control: AuthoredResourceInspection(
                resource: use,
                part: ResourcePart(
                  editorRootPath.field("values").field(field.value),
                  name: "${document.nameOf(field)} of ${document.nameOf(use)}",
                  leftOut:
                      document.mayLeaveToBook(field, book: binding.resource)
                      ? "The book's own value counts here"
                      : null,
                ),
                workspace: binding.workspace,
                commands: commands,
                openResource: openResource,
              ),
            ),
          },
        if (shown.length < uses.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Button(
              label: "Show all ${uses.length} uses",
              icon: const Icon(Icons.expand_more_rounded),
              strength: ButtonStrength.plain,
              size: ButtonSize.small,
              onPressed: () => all.value = true,
            ),
          ),
      ],
    );
  }

  /// Opens [use].
  Widget _name(AuthoringDocument document, skir.ResourceId use) {
    final open = openResource;
    final icon = resourceAppearanceIn(document.catalog, document, use)?.icon;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      heightFactor: 1,
      child: Button(
        label: document.nameOf(use),
        icon: icon == null ? null : ResourceIcon(icon: icon, size: 16),
        strength: ButtonStrength.plain,
        size: ButtonSize.small,
        onPressed: open == null ? null : () => open(use),
      ),
    );
  }

  /// Whether what a use fills in for [field] is one value, which has room
  /// beside the name of the use.
  static bool _isShort(AuthoringDocument document, skir.ResourceId field) {
    final holds = document
        .resource(field)
        ?.configuration
        .arguments
        .firstOrNull
        ?.type;
    return switch (holds.withoutNullableWrappers) {
      null || skir.TypeUse_scalarWrapper() => true,
      skir.TypeUse_namedWrapper(:final value) =>
        document.catalog.published(value.definition)?.definition.representation
            is skir.RepresentationTemplate_scalarWrapper,
      _ => false,
    };
  }
}
