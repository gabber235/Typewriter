import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Where the presentation of an override leaves room for what it changes of its
/// variable. The Realm names it, since only the panel knows, while a creator
/// edits, which fields and keys that variable has.
const overrideTargetSlot = "override.target";

/// Which field of its variable the override that [scope] shows changes, when
/// that variable holds a thing, and for which of its keys.
final class OverrideTargetEditor extends StatelessWidget {
  const OverrideTargetEditor({
    required this.scope,
    required this.document,
    required this.edit,
    required this.prepareValue,
    super.key,
  });

  final PortablePresentationScope scope;
  final AuthoringDocument document;
  final RealmEditingBinding? edit;
  final Future<skir.PreparedValue> Function(
    skir.ValuePreparationRequest request,
  )?
  prepareValue;

  @override
  Widget build(BuildContext context) {
    final entry = scope.location(_entry)?.resource;
    final target = entry == null ? null : document.overrideTargetOf(entry);
    if (entry == null || target == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space3,
      children: [
        if (target.fields case final fields?)
          _field(context, _at(entry, "field"), fields, target.field),
        FilledInputsEditor(
          slot: overrideTargetSlot,
          title: "For",
          values: _at(entry, "keys"),
          rows: target.keys,
          whenOpen: "Every one",
          scope: scope,
          document: document,
          edit: edit,
          prepareValue: prepareValue,
        ),
      ],
    );
  }

  Widget _field(
    BuildContext context,
    skir.ValueLocation at,
    Map<String, String> fields,
    String chosen,
  ) {
    final edit = this.edit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Text("Field", style: context.theme.textTheme.labelMedium),
        Dropdown<String>(
          semanticLabel: "Field",
          selected: fields.containsKey(chosen) ? chosen : null,
          enabled: edit != null && scope.enabled && !scope.readOnly,
          initialization: SelectionInitializationPolicy.explicit,
          look: const FieldLook(
            hint: "Choose a field",
            help: "The part of the variable this changes",
          ),
          choices: [
            for (final MapEntry(key: id, value: name) in fields.entries)
              Choice(value: id, label: name),
          ],
          onSelected: (id) {
            if (id == chosen) return;
            edit?.edit(
              label: "Choose ${fields[id]}",
              apply: (edit) => edit.set(at, skir.DataValue.wrapStringValue(id)),
            );
          },
        ),
      ],
    );
  }

  static skir.ValueLocation _at(skir.ResourceId entry, String field) =>
      skir.ValueLocation(resource: entry, path: editorRootPath.field(field));
}

/// The override itself, as its own presentation binds it.
final _entry = skir.BindingRef(
  bindingId: configuredValueBindingId,
  path: skir.ValuePath(segments: const []),
);
