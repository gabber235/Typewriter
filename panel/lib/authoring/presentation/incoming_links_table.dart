import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What every link into an entry fills in for each of its inputs, so that a
/// creator fills them all in from one place. It shows nothing for an entry
/// without inputs, or one no link leads to.
final class IncomingLinksTable extends StatelessWidget {
  const IncomingLinksTable({
    required this.binding,
    required this.commands,
    required this.openResource,
    super.key,
  });

  /// The editing of the entry the links lead to.
  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  Widget build(BuildContext context) {
    final document = binding.document;
    final inputs = document.inputsOf(binding.resource);
    final links = inputs.isEmpty
        ? const <IncomingLink>[]
        : document.linksInto(binding.resource);
    if (links.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space3,
      children: [
        const SectionTitle(title: "Incoming links"),
        for (final input in inputs)
          _InputColumn(
            key: ValueKey(input.key),
            input: input,
            links: links,
            binding: binding,
            commands: commands,
            openResource: openResource,
          ),
      ],
    );
  }
}

/// What each of [links] fills in for one [input].
final class _InputColumn extends HookWidget {
  const _InputColumn({
    required this.input,
    required this.links,
    required this.binding,
    required this.commands,
    required this.openResource,
    super.key,
  });

  /// Each value is a whole editor, so an entry that many links lead to shows
  /// the rest only when asked.
  static const _shownAtFirst = 20;

  final EntryInput input;
  final List<IncomingLink> links;
  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  Widget build(BuildContext context) {
    final all = useState(false);
    final cells = [
      for (final link in links)
        for (final value in link.inputs)
          if (value.input?.key == input.key) (link: link, item: value.item),
    ];
    final open = [
      for (final (:link, :item) in cells)
        if (item == null) link,
    ];
    final shown = all.value ? cells : cells.take(_shownAtFirst);
    final quiet = context.theme.textTheme.bodySmall?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        Text(input.name, style: context.theme.textTheme.titleSmall),
        Text(
          [
            switch (input.type) {
              final type? => binding.document.typeUseName(type),
              null => "This input has no type yet",
            },
            if (input.needed) "needed",
            if (open.isNotEmpty)
              "${open.length} of ${cells.length} links are still open",
          ].join(", "),
          style: quiet,
        ),
        for (final (:link, :item) in shown)
          _LinkCell(
            // A value that is filled in is stored under the key of its input,
            // so its row stays the same row.
            key: ValueKey((link.record, item?.value ?? input.key)),
            input: input,
            link: link,
            item: item,
            open: open,
            binding: binding,
            commands: commands,
            openResource: openResource,
          ),
        if (shown.length < cells.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Button(
              label: "Show all ${cells.length} links",
              icon: const Icon(Icons.expand_more_rounded),
              strength: ButtonStrength.plain,
              size: ButtonSize.small,
              onPressed: () => all.value = true,
            ),
          ),
      ],
    );
  }
}

/// What one [link] fills in for [input]: its value [item], or a way to give it
/// one while that is null.
final class _LinkCell extends HookWidget {
  const _LinkCell({
    required this.input,
    required this.link,
    required this.item,
    required this.open,
    required this.binding,
    required this.commands,
    required this.openResource,
    super.key,
  });

  final EntryInput input;
  final IncomingLink link;
  final skir.ItemId? item;

  /// The links that fill in nothing for [input] yet.
  final List<IncomingLink> open;
  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  Widget build(BuildContext context) {
    final origin = binding.document.originOf(link.link);
    final appearance = resourceAppearanceIn(
      binding.document.catalog,
      binding.document,
      link.link.source,
    );
    final name = "${input.name} from $origin";
    final editable = binding.control.canEdit;
    final openSource = openResource;
    final value = useFocusNode(skipTraversal: true, canRequestFocus: false);
    // The button that was pressed is gone then, so the focus goes on in the
    // value.
    Future<void> thenEdit(Future<EditStageResult> change) async {
      if (await change is EditStageRejected) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        value.traversalDescendants.firstOrNull?.requestFocus();
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Button(
                  label: origin,
                  icon: switch (appearance?.icon) {
                    final icon? => ResourceIcon(icon: icon, size: 16),
                    null => null,
                  },
                  strength: ButtonStrength.plain,
                  size: ButtonSize.small,
                  onPressed: openSource == null
                      ? null
                      : () => openSource(link.link.source),
                ),
              ),
            ),
            if (item case final item?) ...[
              if (commands.formulas.display case final display?
                  when open.isNotEmpty)
                Button.icon(
                  label: "Fill down $name",
                  size: ButtonSize.small,
                  onPressed: editable
                      ? () => thenEdit(
                          binding.fillDown(
                            link.valueAt(item),
                            input,
                            open: open,
                            display: display,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.arrow_downward_rounded),
                ),
              Button.icon(
                label: "Clear $name",
                size: ButtonSize.small,
                onPressed: editable
                    ? () => binding.clearInput(link.values, item)
                    : null,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ],
        ),
        Focus(
          focusNode: value,
          child: switch (item) {
            final item? => AuthoredResourceInspection(
              resource: link.link.source,
              part: link.valueAt(item).path.field("value"),
              partName: name,
              workspace: binding.workspace,
              commands: commands,
              openResource: openResource,
            ),
            null => Button(
              label: "Fill in $name",
              icon: const Icon(Icons.add_rounded),
              onPressed: editable && input.type != null
                  ? () => thenEdit(
                      binding.fillIn(
                        link.values,
                        input,
                        prepareValue: commands.prepareValue,
                      ),
                    )
                  : null,
            ),
          },
        ),
      ],
    );
  }
}
