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
    return Block(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space4,
        children: [
          const InputsTitle("What each link gives"),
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
      ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        EntryInputHeading(
          input: input,
          document: binding.document,
          open: open.isEmpty
              ? null
              : "${open.length} of ${cells.length} links are still open",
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

    return Block(
      room: EdgeInsets.all(context.spacing.space2),
      child: Column(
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
              ] else
                FillInButton(
                  about: name,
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
            ],
          ),
          Focus(
            focusNode: value,
            child: switch (item) {
              final item? => AuthoredResourceInspection(
                resource: link.link.source,
                part: ResourcePart(
                  link.valueAt(item).path.field("value"),
                  name: name,
                ),
                workspace: binding.workspace,
                commands: commands,
                openResource: openResource,
              ),
              null => const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }
}

/// What an entry asks for, over what links fill in for it.
class EntryInputHeading extends StatelessWidget {
  const EntryInputHeading({
    required this.input,
    required this.document,
    this.open,
    this.about,
    super.key,
  });

  final EntryInput input;
  final AuthoringDocument document;

  /// Tells that something is not filled in yet.
  final String? open;

  /// What it means that this is not filled in, when nothing is missing.
  final String? about;

  @override
  Widget build(BuildContext context) {
    final quiet = helperTextStyleOf(context).resolve({});
    final open = this.open;
    final urgent = input.needed || input.type == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Row(
          spacing: context.spacing.space2,
          children: [
            Flexible(
              child: Text(
                input.name,
                style: context.theme.textTheme.bodyMedium,
              ),
            ),
            Flexible(
              child: Text(switch (input.type) {
                final type? => document.typeUseName(type),
                null => "This input has no type yet",
              }, style: quiet),
            ),
          ],
        ),
        if (about case final about?) Text(about, style: quiet),
        if (open != null)
          Row(
            spacing: context.spacing.space1,
            children: [
              Icon(
                Icons.pending_outlined,
                size: 16,
                color: urgent ? context.colors.warning : quiet.color,
              ),
              Flexible(child: Text(open, style: quiet)),
            ],
          ),
      ],
    );
  }
}

/// Gives what a link fills in [about] its target a first value.
class FillInButton extends StatelessWidget {
  const FillInButton({required this.about, required this.onPressed, super.key});

  /// Which value of which link.
  final String about;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Button(
    label: "Fill in",
    tooltip: "Fill in $about",
    hint: about,
    size: ButtonSize.small,
    icon: const Icon(Icons.add_rounded),
    onPressed: onPressed,
  );
}

/// Names a list of inputs the way a field names what it holds.
class InputsTitle extends StatelessWidget {
  const InputsTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(title, style: context.theme.textTheme.labelLarge),
  );
}
