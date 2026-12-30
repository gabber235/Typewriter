part of "authored_resource_inspection.dart";

/// The realm supplies ordered layers and write bindings. The panel only owns
/// which unused sections the creator has opened and the current input draft.
final class _InspectorSections extends HookWidget {
  const _InspectorSections({
    required this.binding,
    required this.commands,
    required this.openResource,
    this.expand,
    this.keepOpen,
    this.creationOnly = false,
    super.key,
  });

  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final ValueChanged<skir.ResourceId>? openResource;
  final skir.InspectorExpansion? expand;
  final ValueChanged<skir.InspectorSectionId>? keepOpen;

  /// A workspace shows the members, so it only needs the way to add one.
  final bool creationOnly;

  @override
  Widget build(BuildContext context) {
    final workspace = useListenable(binding.workspace);
    final revision = workspace.workspace.revision;
    final retry = useState(0);
    final opened = useState(<skir.InspectorSectionId>{});
    // A reset can remove the last source. Keep its section open at the
    // inspector root, regardless of how deeply the edited field is nested.
    final reveal =
        keepOpen ??
        (skir.InspectorSectionId id) {
          opened.value = {...opened.value, id};
        };
    final response = useFuture(
      useMemoized(() => binding.inspect(commands, expand: expand), [
        binding,
        commands,
        revision,
        expand,
        retry.value,
      ]),
    );
    // A refresh runs after every edit. The rows stay until newer ones replace
    // them, so a slow or failed answer never takes away a value or a draft.
    final latest = useRef<List<skir.InspectorSection>?>(null);
    final done = response.connectionState == ConnectionState.done;
    if (done) latest.value = response.data ?? latest.value;
    final all = latest.value ?? const <skir.InspectorSection>[];
    final styles = [
      for (final section in all)
        if (section.writer == skir.InspectorWriter.newConfiguration) section.id,
    ];
    final sections = creationOnly
        ? const <skir.InspectorSection>[]
        : all
              .where(
                (section) =>
                    section.writer != skir.InspectorWriter.newConfiguration,
              )
              .toList();
    final error = done ? response.error : null;
    if (error == null && sections.isEmpty && styles.isEmpty) {
      return const SizedBox.shrink();
    }
    final ready = done && error == null;
    final unused = sections
        .where(
          (section) =>
              section.writer == skir.InspectorWriter.configuration &&
              section.sources.isEmpty &&
              !opened.value.contains(section.id),
        )
        .toList();
    String title(skir.InspectorSectionId id) => binding.document
        .typeUseName(skir.TypeUse.wrapNamed(id.subjectType))
        .titleCase();
    Future<void> choose() async {
      final id = await showDialog<skir.InspectorSectionId>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text("Add configuration"),
          children: [
            for (final section in unused)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, section.id),
                child: Text(title(section.id)),
              ),
          ],
        ),
      );
      if (id != null && context.mounted) reveal(id);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        if (error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  error is StateError
                      ? error.message
                      : "Unable to load inspector sections",
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.refresh),
                onPressed: () => retry.value++,
                label: const Text("Retry"),
              ),
            ],
          ),
        if (expand == null &&
            sections.any((s) => s.writer == skir.InspectorWriter.configuration))
          const SectionTitle(title: "Configurations"),
        for (final section in sections)
          if (expand != null || !unused.contains(section))
            Column(
              key: ValueKey(section.id),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (expand == null)
                  Text(
                    title(section.id),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                for (final field in section.fields)
                  if (field.expandable)
                    ExpansionTile(
                      key: ValueKey(field.path),
                      tilePadding: EdgeInsets.zero,
                      title: Text(field.label),
                      children: [
                        _InspectorSections(
                          binding: binding,
                          commands: commands,
                          openResource: openResource,
                          keepOpen: reveal,
                          expand: skir.InspectorExpansion(
                            section: section.id,
                            path: field.path,
                          ),
                        ),
                      ],
                    )
                  else if (section.writer == skir.InspectorWriter.readOnly)
                    _LayeredValue(
                      key: ValueKey(field.path),
                      document: binding.document,
                      subject: binding.resource,
                      field: field,
                      openResource: openResource,
                    )
                  else
                    _InspectorField(
                      key: ValueKey(field.path),
                      binding: binding,
                      commands: commands,
                      section: section,
                      field: field,
                      openResource: openResource,
                      enabled:
                          error == null &&
                          !binding.blocked &&
                          workspace.state.available,
                      waiting: !done,
                      onChange: () => reveal(section.id),
                    ),
              ],
            ),
        if (expand == null && unused.isNotEmpty)
          TextButton.icon(
            onPressed: ready ? choose : null,
            icon: const Icon(Icons.add),
            label: const Text("Add configuration"),
          ),
        if (styles.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _NewConfigurationButton(
              styles: {for (final style in styles) style: title(style)},
              onCreate: ready && !binding.blocked && workspace.state.available
                  ? (style, request) => binding.changeConfiguration(
                      commands,
                      style,
                      editorRootPath,
                      request,
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

extension on skir.InspectorField {
  String get label => switch (path.segments.last) {
    skir.PathSegment_fieldWrapper(:final value) => value.name.titleCase(),
    _ => "Value",
  };

  /// What a person reads for [stored], one of the values of this field.
  String summary(AuthoringDocument document, skir.DataValue? stored) {
    if (stored == null) return "No value";
    final value = stored.authoredPayload;
    final formula = stored.authoredActualType == skir.formulaUse
        ? stored
        : stored.authoredField("formula");
    if (formula?.authoredField("source")?.authoredString
        case final expression?) {
      return expression;
    }
    return switch (value) {
      skir.DataValue.unfilled => "Unfinished",
      skir.DataValue.null_ => "None",
      skir.DataValue_stringValueWrapper(:final value) =>
        value.isEmpty ? "Empty text" : value,
      skir.DataValue_integerWrapper(:final value) => value,
      skir.DataValue_floatWrapper(:final value) => value.toString(),
      skir.DataValue_decimalWrapper(:final value) => value,
      skir.DataValue_booleanWrapper(:final value) => value ? "On" : "Off",
      skir.DataValue_listValueWrapper(:final value) ||
      skir.DataValue_setValueWrapper(
        :final value,
      ) => "${value.items.length} items",
      skir.DataValue_mapValueWrapper(:final value) =>
        "${value.rows.length} entries",
      _ => document.typeUseName(type),
    };
  }
}

/// Why something reads as it does: every value that can count, from the one
/// with the last word down to what is there without any of them.
final class _LayeredValue extends StatelessWidget {
  const _LayeredValue({
    required this.document,
    required this.subject,
    required this.field,
    required this.openResource,
    super.key,
  });

  final AuthoringDocument document;
  final skir.ResourceId subject;
  final skir.InspectorField field;
  final ValueChanged<skir.ResourceId>? openResource;

  String source(skir.ResourceId id, skir.ResourceId? book) => switch (book) {
    final book? => "${document.nameOf(id)} in ${document.nameOf(book)}",
    null => document.nameOf(id),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: [
          Text(field.label, style: theme.textTheme.labelMedium),
          for (final layer in field.layers)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field.summary(document, layer.value),
                  style: theme.textTheme.bodyLarge,
                ),
                if (layer.during case final during?)
                  Text(
                    "While ${field.summary(document, during)}",
                    style: theme.textTheme.bodySmall,
                  ),
                if (layer.at?.resource case final id? when id != subject)
                  InkWell(
                    onTap: openResource == null
                        ? null
                        : () => openResource!(id),
                    child: Text(
                      source(id, layer.book),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  )
                else
                  Text(
                    "What is saved, or this default",
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

final class _InspectorField extends HookWidget {
  const _InspectorField({
    required this.binding,
    required this.commands,
    required this.section,
    required this.field,
    required this.openResource,
    required this.enabled,
    required this.waiting,
    required this.onChange,
    super.key,
  });

  final RealmEditingBinding binding;
  final AuthoredResourceCommands commands;
  final skir.InspectorSection section;
  final skir.InspectorField field;
  final ValueChanged<skir.ResourceId>? openResource;
  final bool enabled;

  /// Whether a newer answer is on its way, so nothing here can change yet.
  final bool waiting;
  final VoidCallback onChange;

  String source(skir.InspectorLayer? layer) {
    if (layer == null) return "No value";
    final id = layer.at?.resource;
    if (id == null) return "Extension default";
    if (id == section.local) return "Overridden here";
    final record = binding.document.resource(id);
    return record == null
        ? "Shared source"
        : binding.document.catalog.appearanceOf(record).label;
  }

  /// Whether [layer] comes from another resource that can be opened.
  bool _links(skir.InspectorLayer? layer) {
    final id = layer?.at?.resource;
    return id != null && id != section.local && openResource != null;
  }

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final expanded = useState(false);
    final first = field.layers.firstOrNull;
    final local = section.local != null && first?.at?.resource == section.local;
    final editable = section.writer == skir.InspectorWriter.configuration;
    final linked = _links(first);
    final resettable = editable && (local || field.canPin);
    final theme = Theme.of(context);

    // Another source can take away the control that has focus. The row itself
    // stays, so focus moves to the control every editable row has.
    final edit = useFocusNode();
    final originLink = useFocusNode();
    final reset = useFocusNode();
    final sources = useFocusNode();
    final leaving = [
      if (!linked) originLink,
      if (!resettable) reset,
      if (field.layers.length < 2) sources,
    ];
    useEffect(() {
      if (editable && leaving.any((node) => node.hasFocus)) edit.requestFocus();
      return null;
    });

    Future<EditStageResult> change(skir.ConfigurationChange action) async {
      busy.value = true;
      onChange();
      try {
        return await binding.changeConfiguration(
          commands,
          section.id,
          field.path,
          action,
        );
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Widget action({
      required FocusNode focus,
      required String tooltip,
      required IconData icon,
      required VoidCallback onPressed,
    }) {
      final pending = waiting || busy.value;
      final media = MediaQuery.of(context);
      return MediaQuery(
        key: ObjectKey(focus),
        // Flutter takes focus from a disabled button, except in directional
        // navigation. A pending button is only disabled until the answer, so
        // it keeps its focus.
        data: pending
            ? media.copyWith(navigationMode: NavigationMode.directional)
            : media,
        child: IconButton(
          focusNode: focus,
          tooltip: tooltip,
          icon: Icon(icon),
          onPressed: enabled && !pending ? onPressed : null,
        ),
      );
    }

    Widget origin(skir.InspectorLayer layer, {FocusNode? focus}) {
      final linked = _links(layer);
      final label = Text(
        source(layer),
        style: theme.textTheme.bodySmall?.copyWith(
          color: linked
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
      );
      if (!linked) return label;
      return Tooltip(
        message: "Open source for ${field.label}",
        child: InkWell(
          focusNode: focus,
          onTap: () => openResource!(layer.at!.resource),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: label),
              SizedBox(width: context.spacing.space1),
              const Icon(Icons.open_in_new, size: 14),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(field.label, style: theme.textTheme.labelMedium),
                    Text(
                      field.summary(binding.document, first?.value),
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (first != null) origin(first, focus: originLink),
                  ],
                ),
              ),
              if (resettable)
                action(
                  focus: reset,
                  tooltip: local
                      ? "Reset ${field.label} to ${source(field.layers.elementAtOrNull(1))}"
                      : "Pin ${field.label}",
                  icon: local ? Icons.restart_alt : Icons.push_pin_outlined,
                  onPressed: () => change(
                    local
                        ? skir.ConfigurationChange.unset
                        : skir.ConfigurationChange.wrapPin(first!.value),
                  ),
                ),
              if (editable)
                action(
                  focus: edit,
                  tooltip: local
                      ? "Edit ${field.label}"
                      : "Override ${field.label}",
                  icon: Icons.edit_outlined,
                  onPressed: () => _edit(context, change),
                ),
            ],
          ),
          if (field.layers.length > 1)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                focusNode: sources,
                onPressed: () => expanded.value = !expanded.value,
                icon: Icon(
                  expanded.value ? Icons.expand_less : Icons.expand_more,
                ),
                label: Text(
                  expanded.value ? "Hide sources" : "Show all sources",
                ),
              ),
            ),
          if (expanded.value)
            for (final layer in field.layers.skip(1))
              Padding(
                padding: EdgeInsets.only(left: context.spacing.space3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(field.summary(binding.document, layer.value)),
                    origin(layer),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    Future<EditStageResult> Function(skir.ConfigurationChange) change,
  ) async {
    // A shared formula would bind inherited to a different source here.
    final own = field.layers.firstWhereOrNull(
      (layer) => section.local != null && layer.at?.resource == section.local,
    );
    final initial = own ?? (field.canPin ? field.layers.firstOrNull : null);
    final draft = OperationInputDraft(
      catalog: binding.document.catalog,
      type: field.type,
      value: initial?.value ?? skir.DataValue.unfilled,
    );
    // A server fills the override itself. Without one there is nothing saved
    // here to fill, and a shared source is never filled from this field.
    final followed = switch (own?.at) {
      final at? => FollowedDraft(
        editing: binding.workspace,
        draft: draft,
        at: at,
      ),
      null => null,
    };
    final capabilities = PortablePresentationCapabilities(
      prepareValue: commands.prepareValue,
      watchSearch: commands.watchSearch,
      openResource: openResource,
    );
    final host = draft.createHost(
      savedAt: own?.at,
      reported: (type) => RealmReportedRows(
        editing: binding.workspace,
        read: commands.readCollection,
        type: type,
      ),
      capabilities: capabilities,
    );
    try {
      await showDialog<void>(
        context: context,
        builder: (dialog) => HookConsumer(
          builder: (editor, ref, _) {
            final sending = useState(false);
            final filling = useState(false);
            final error = useState<String?>(null);
            final scope = ref.watch(selectedAuthoringScopeProvider);
            final engines = scope == null
                ? null
                : EngineActions.watch(editor, ref, scope);
            final availabilityOf = useMemoized(() => engines?.availabilityOf, [
              engines?.events,
              engines?.destination,
            ]);
            Future<PortablePresentationWriteResult> fill(
              skir.DataValue event,
              skir.ValueLocation into,
            ) async {
              error.value = null;
              if (followed == null || !followed.showsSaved) {
                return PortablePresentationWriteResult.rejected([
                  PortablePresentationDiagnostic(
                    code: "override_changed",
                    message:
                        "This value is not the saved one. Set the override and "
                        "save it first, or cancel",
                    severity: skir.DiagnosticSeverity.error,
                  ),
                ]);
              }
              filling.value = true;
              try {
                return await engines!.fill(event, into);
              } finally {
                if (editor.mounted) filling.value = false;
              }
            }

            host.capabilities = capabilities.copyWith(
              emitEvent: engines?.emit,
              fillField: engines == null ? null : fill,
              watchEvent: availabilityOf,
            );
            return PopScope(
              canPop: !sending.value,
              child: AlertDialog(
                title: Text("Override ${field.label}"),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AbsorbPointer(
                          absorbing: sending.value,
                          child: ExcludeFocus(
                            excluding: sending.value,
                            child: PortablePresentationRenderer(
                              host: host,
                              hostContext:
                                  engines?.hostContext() ?? HostContext.empty,
                              onStatus: (message) => error.value = message,
                            ),
                          ),
                        ),
                        if (error.value case final message?) Text(message),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: sending.value
                        ? null
                        : () => Navigator.pop(dialog),
                    child: const Text("Cancel"),
                  ),
                  FilledButton(
                    onPressed: sending.value || filling.value
                        ? null
                        : () async {
                            if (!context.mounted) {
                              error.value = "This field is no longer available. Copy your changes before closing.";
                              return;
                            }
                            sending.value = true;
                            final result = await change(
                              skir.ConfigurationChange.wrapSet(draft.value),
                            );
                            if (!dialog.mounted) return;
                            if (result case EditStageRejected(:final message)) {
                              error.value = message;
                              sending.value = false;
                            } else {
                              Navigator.pop(dialog);
                            }
                          },
                    child: const Text("Set override"),
                  ),
                ],
              ),
            );
          },
        ),
      );
    } finally {
      followed?.dispose();
      host.dispose();
      draft.dispose();
    }
  }
}
