import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Changes several resources at once, in the layout of the first of them.
///
/// A field shows its value while it is the same everywhere, and changing it
/// changes it everywhere, in one step to undo. Where they differ the field says
/// so and offers the values that are there. Links, names and places on a page
/// belong to one resource, so they are left out.
class SeveralResourcesInspection extends StatefulWidget {
  const SeveralResourcesInspection({
    required this.resources,
    required this.workspace,
    required this.commands,
    this.openResource,
    super.key,
  });

  final List<skir.ResourceId> resources;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;

  @override
  State<SeveralResourcesInspection> createState() =>
      _SeveralResourcesInspectionState();
}

class _SeveralResourcesInspectionState
    extends State<SeveralResourcesInspection> {
  late final RealmEditingBinding _binding = widget.workspace.attachTogether(
    widget.resources,
  );

  /// The differing fields that take a new value for all.
  final _replacing = <String>{};

  @override
  void dispose() {
    _binding.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _binding,
    builder: (context, _) {
      final document = _binding.document;
      final records = [
        for (final resource in widget.resources) ?document.resource(resource),
      ];
      if (records.length != widget.resources.length) {
        return const SizedBox.shrink();
      }
      final first = widget.resources.first;
      skir.ValueLocation at(String field) => skir.ValueLocation(
        resource: first,
        path: editorRootPath.field(field),
      );
      final fields = _sharedFields(document, records);
      final shared = fields.map((field) => field.name).toSet();
      final withheld = {
        for (final field in records.first.fields)
          if (!shared.contains(field.name)) at(field.name),
      };
      if (shared.isEmpty) {
        return Text(
          "These have nothing in common to change here. Choose one of them to "
          "see its fields.",
          style: context.theme.textTheme.bodyMedium?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        );
      }
      return PresentationEnvironment(
        host: HostContext(
          selectionCount: records.length,
          withheldFields: withheld,
        ).within(PresentationEnvironment.hostOf(context)),
        child: FieldStandIns(
          fields: {
            for (final field in fields)
              if (field.differs && !_replacing.contains(field.name))
                at(field.name): (label) => _DifferingField(
                  key: ValueKey(field.name),
                  label: label,
                  document: document,
                  type: field.type,
                  values: field.values,
                  onChosen: _binding.blocked
                      ? null
                      : (value) => _setEverywhere(label, field.name, value),
                  onReplace: _binding.blocked
                      ? null
                      : () => setState(() => _replacing.add(field.name)),
                ),
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space3,
            children: [
              AuthoredResourceEditor(
                resource: first,
                document: document,
                edit: _binding,
                role: skir.PresentationRole.inspector,
                budget: skir.EvaluationBudget(
                  maxSteps: 10000,
                  maxCollectionItems: 10000,
                ),
                watchSearch: widget.commands.watchSearch,
                reload: widget.commands.reload,
                onStatus: _binding.reportStatus,
                openResource: widget.openResource,
                prepareValue: widget.commands.prepareValue,
                readOnly: !_binding.control.canEdit,
              ),
              if (_binding.status case final message?)
                Text(
                  message,
                  style: context.theme.textTheme.bodySmall?.copyWith(
                    color: context.colors.contentDanger,
                  ),
                ),
              ApplyControls(control: _binding.control),
            ],
          ),
        ),
      );
    },
  );

  void _setEverywhere(String label, String field, skir.DataValue value) {
    widget.workspace.edit(
      label: "Change $label",
      apply: (edit) {
        for (final resource in widget.resources) {
          edit.set(
            skir.ValueLocation(
              resource: resource,
              path: editorRootPath.field(field),
            ),
            value,
          );
        }
      },
    );
  }

  List<_SharedField> _sharedFields(
    AuthoringDocument document,
    List<skir.AuthoringRecord> records,
  ) {
    final catalog = document.catalog;
    final titles = {
      for (final record in records) ?catalog.nameFieldOf(record.configuration),
    };
    return [
      for (final field in records.first.fields)
        if (!titles.contains(editorRootPath.field(field.name)))
          if (_isShared(catalog, records, field.name))
            _SharedField(
              field.name,
              _typeOf(catalog, records.first, field.name),
              [for (final record in records) record.authoredField(field.name)!],
            ),
    ];
  }

  skir.TypeUse? _typeOf(
    CheckedEditorCatalog catalog,
    skir.AuthoringRecord record,
    String field,
  ) => catalog.valueTypeAt(record.configuration, editorRootPath.field(field));

  bool _isShared(
    CheckedEditorCatalog catalog,
    List<skir.AuthoringRecord> records,
    String field,
  ) {
    final path = editorRootPath.field(field);
    final types = <skir.TypeUse?>{};
    for (final record in records) {
      if (record.authoredField(field) == null ||
          catalog.placementField(record.configuration) == path) {
        return false;
      }
      types.add(_typeOf(catalog, record, field));
    }
    final type = types.singleOrNull;
    return type != null && !catalog.leadsElsewhere(type);
  }
}

/// A field all chosen resources have, with the value each of them has there.
@immutable
class _SharedField {
  const _SharedField(this.name, this.type, this.values);

  final String name;
  final skir.TypeUse? type;
  final List<skir.DataValue> values;

  bool get differs => values.skip(1).any((it) => !it.saysTheSameAs(values[0]));
}

/// Says that the chosen resources differ, and makes them the same.
class _DifferingField extends StatelessWidget {
  const _DifferingField({
    required this.label,
    required this.document,
    required this.type,
    required this.values,
    required this.onChosen,
    required this.onReplace,
    super.key,
  });

  /// More than this is a list to search, not a choice.
  static const _offered = 6;

  final String label;
  final AuthoringDocument document;
  final skir.TypeUse? type;
  final List<skir.DataValue> values;
  final ValueChanged<skir.DataValue>? onChosen;
  final VoidCallback? onReplace;

  @override
  Widget build(BuildContext context) {
    final found = <({skir.DataValue value, int times})>[];
    for (final value in values) {
      final at = found.indexWhere((it) => it.value.saysTheSameAs(value));
      if (at < 0) {
        found.add((value: value, times: 1));
      } else {
        found[at] = (value: found[at].value, times: found[at].times + 1);
      }
    }
    final common = found.sortedBy<num>((it) => -it.times);
    final onChosen = this.onChosen;
    return _Labelled(
      label: label,
      child: ContextMenuRegion(
        enableGestures: false,
        matchWidth: true,
        items: [
          MenuItem.section(
            label: "Use one for all",
            items: [
              for (final it in common.take(_offered))
                MenuItem(
                  label: _short(it.value.describe(document, type: type)),
                  icon: switch (it.value.colorOf(type)) {
                    final color? => _Swatch(color),
                    null => null,
                  },
                  detail: "In ${it.times} of ${values.length}",
                  onPressed: onChosen == null ? null : () => onChosen(it.value),
                ),
            ],
          ),
          const MenuItem.divider(),
          MenuItem(
            label: "Write a new value for all",
            icon: const Icon(Icons.edit_outlined),
            onPressed: onReplace,
          ),
        ],
        builder: (context, menu, _) => Well(
          enabled: onChosen != null,
          open: menu.isOpen,
          child: Pressable(
            label: "$label, ${found.length} different values",
            onPressed: onChosen == null
                ? null
                : ContextMenuRegion.onPress(menu),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: controlHeight),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space3,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        "${found.length} different values",
                        style: context.theme.textTheme.bodyMedium?.copyWith(
                          color: Surface.secondaryForegroundOf(context),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                    const Icon(Icons.unfold_more_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _short(String text) {
    final line = text.split("\n").first.trim();
    if (line.isEmpty) return "Empty";
    return line.length <= 40 ? line : "${line.substring(0, 39)}…";
  }
}

/// The label of a field, the same as above the fields of one resource.
class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Text(label, style: context.theme.textTheme.labelLarge),
      child,
    ],
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: context.shapes.smallBorderRadius,
    ),
    child: const SizedBox.square(dimension: 18),
  );
}

extension on CheckedEditorCatalog {
  /// Whether a value of [type] points at another resource.
  bool leadsElsewhere(skir.TypeUse type) => switch (type) {
    skir.TypeUse_nullableWrapper(:final value) => leadsElsewhere(value.value),
    skir.TypeUse_namedWrapper(:final value) =>
      published(value.definition)?.definition.representation
              is skir.RepresentationTemplate_linkWrapper ||
          value.arguments.any(leadsElsewhere),
    _ => false,
  };
}

extension on skir.DataValue {
  /// Whether a person sees the same here and in [other]. Items have an identity
  /// of their own in every resource, which nobody sees.
  bool saysTheSameAs(skir.DataValue other) =>
      const DeepCollectionEquality().equals(_said, other._said);

  Object? get _said => switch (this) {
    skir.DataValue_namedWrapper(:final value) => [
      value.actualType,
      value.payload._said,
    ],
    skir.DataValue_recordWrapper(:final value) => {
      for (final field in value.fields) field.name: field.value._said,
    },
    skir.DataValue_listValueWrapper(:final value) => [
      for (final item in value.items) item.value._said,
    ],
    skir.DataValue_setValueWrapper(:final value) => [
      for (final item in value.items) item.value._said,
    ],
    skir.DataValue_mapValueWrapper(:final value) => [
      for (final row in value.rows) [row.key._said, row.value._said],
    ],
    _ => this,
  };
}
