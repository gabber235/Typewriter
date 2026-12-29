import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Where the presentation of a link leaves room for what it fills in. The Realm
/// names it, since only the panel knows which inputs the link leads to.
const linkInputsSlot = "chain.link.inputs";

/// What the link that [scope] shows fills in for the inputs of the entry it
/// leads to: one row per input, also for one that is still open.
final class LinkInputsEditor extends StatelessWidget {
  const LinkInputsEditor({
    required this.scope,
    required this.document,
    required this.edit,
    required this.prepareValue,
    super.key,
  });

  /// The scope of the link's own presentation.
  final PortablePresentationScope scope;
  final AuthoringDocument document;
  final RealmEditingBinding? edit;
  final Future<skir.PreparedValue> Function(
    skir.ValuePreparationRequest request,
  )?
  prepareValue;

  @override
  Widget build(BuildContext context) {
    final link = scope.location(_link);
    final values = link == null ? null : document.filledListOf(link);
    if (link == null || values == null) return const SizedBox.shrink();
    return FilledInputsEditor(
      slot: linkInputsSlot,
      title: "Fills in",
      values: values,
      rows: document.linkInputsAt(link),
      hintOf: (input, type) => input.needed ? "$type, needed" : type,
      scope: scope,
      document: document,
      edit: edit,
      prepareValue: prepareValue,
    );
  }
}

/// One row per input that a list of filled in values is about, also for one
/// that is still open.
final class FilledInputsEditor extends StatelessWidget {
  const FilledInputsEditor({
    required this.slot,
    required this.title,
    required this.values,
    required this.rows,
    required this.hintOf,
    required this.scope,
    required this.document,
    required this.edit,
    required this.prepareValue,
    super.key,
  });

  /// The slot these rows are in, which sets them apart from other rows.
  final String slot;
  final String title;

  /// The list the values are stored in: a field of what [scope] shows.
  final skir.ValueLocation values;
  final List<LinkInput> rows;

  /// What an open input says about itself, given the name of its type.
  final String Function(EntryInput input, String type) hintOf;
  final PortablePresentationScope scope;
  final AuthoringDocument document;
  final RealmEditingBinding? edit;
  final Future<skir.PreparedValue> Function(
    skir.ValuePreparationRequest request,
  )?
  prepareValue;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        SectionTitle(title: title),
        for (final row in rows)
          switch (row) {
            LinkInput(:final item?, :final input) => _filled(item, input),
            LinkInput(:final input?) => _open(context, input),
            _ => const SizedBox.shrink(),
          },
      ],
    );
  }

  bool get _editable => edit != null && scope.enabled && !scope.readOnly;

  Widget _filled(skir.ItemId item, EntryInput? input) {
    final label = input?.name ?? "No longer an input";
    return Row(
      key: ValueKey(item),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: PortablePresentationNodeRenderer(
            scope: scope,
            node: skir.PresentationNode(
              nodeId: "$slot.${item.value}",
              properties: skir.PresentationProperties.defaultInstance,
              element: skir.PresentationElement.createDefaultPresentation(
                control: skir.BoundControl(
                  binding: skir.BindingRef(
                    bindingId: configuredValueBindingId,
                    path: skir.ValuePath(
                      segments: [
                        values.path.segments.last,
                        skir.PathSegment.createItem(id: item),
                        skir.PathSegment.createField(name: "value"),
                      ],
                    ),
                  ),
                  label: label.portableExpression,
                  description: _typeOf(input)?.portableExpression,
                  prefix: null,
                  semanticLabel: null,
                ),
                presentationId: null,
              ),
              header: null,
            ),
          ),
        ),
        IconButton(
          tooltip: "Clear $label",
          onPressed: _editable ? () => edit!.clearInput(values, item) : null,
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }

  Widget _open(BuildContext context, EntryInput input) {
    final prepare = prepareValue;
    return Column(
      key: ValueKey(input.key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        OutlinedButton.icon(
          onPressed: _editable && prepare != null && input.type != null
              ? () => edit!.fillIn(values, input, prepareValue: prepare)
              : null,
          icon: const Icon(Icons.add),
          label: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text("Fill in ${input.name}"),
          ),
        ),
        Text(switch (_typeOf(input)) {
          final type? => hintOf(input, type),
          null => "This input has no type yet",
        }, style: context.theme.textTheme.bodySmall),
      ],
    );
  }

  String? _typeOf(EntryInput? input) => switch (input?.type) {
    final type? => document.typeUseName(type),
    null => null,
  };
}

/// The link itself, as its own presentation binds it.
final _link = skir.BindingRef(
  bindingId: configuredValueBindingId,
  path: skir.ValuePath(segments: const []),
);
