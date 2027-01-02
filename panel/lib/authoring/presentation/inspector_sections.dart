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
      return done && latest.value != null && !creationOnly && expand == null
          ? Block(
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  "There are no shared values to change here.",
                  style: helperTextStyleOf(context).resolve({}),
                ),
              ),
            )
          : const SizedBox.shrink();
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
        .sentenceCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space3,
      children: [
        if (error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  error is StateError
                      ? error.message
                      : "The shared values could not be loaded. "
                            "What you see may be out of date.",
                ),
              ),
              Button(
                label: "Try again",
                icon: const Icon(Icons.refresh),
                strength: ButtonStrength.plain,
                onPressed: () => retry.value++,
              ),
            ],
          ),
        for (final section in sections)
          if (expand != null || !unused.contains(section))
            _SectionGround(
              key: ValueKey(section.id),
              nested: expand != null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: context.spacing.space3,
                children: [
                  if (expand == null)
                    Text(
                      title(section.id),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  for (final field in section.fields)
                    if (field.expandable)
                      _FoldedFields(
                        key: ValueKey(field.path),
                        label: field.label,
                        child: _InspectorSections(
                          binding: binding,
                          commands: commands,
                          openResource: openResource,
                          keepOpen: reveal,
                          expand: skir.InspectorExpansion(
                            section: section.id,
                            path: field.path,
                          ),
                        ),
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
                        enabled: error == null && !binding.blocked,
                        waiting: !done,
                        onChange: () => reveal(section.id),
                      ),
                ],
              ),
            ),
        if (expand == null && unused.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ContextMenuRegion(
              enableGestures: false,
              items: [
                for (final section in unused)
                  MenuItem(
                    label: title(section.id),
                    onPressed: () => reveal(section.id),
                  ),
              ],
              builder: (context, menu, _) => Button(
                label: "Change shared values here",
                icon: const Icon(Icons.add),
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                onPressed: ready ? ContextMenuRegion.onPress(menu) : null,
              ),
            ),
          ),
        if (styles.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _NewConfigurationButton(
              styles: {for (final style in styles) style: title(style)},
              onCreate: ready && !binding.blocked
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

/// The block a shared section lies on, unless it is part of another one.
class _SectionGround extends StatelessWidget {
  const _SectionGround({required this.nested, required this.child, super.key});

  final bool nested;
  final Widget child;

  @override
  Widget build(BuildContext context) => nested ? child : Block(child: child);
}

extension on skir.InspectorField {
  String get label => switch (path.segments.last) {
    skir.PathSegment_fieldWrapper(:final value) => value.name.sentenceCase(),
    _ => "Value",
  };

  /// What a person reads for [stored], one of the values of this field.
  String summary(AuthoringDocument document, skir.DataValue? stored) {
    if (stored == null) return "Nothing yet";
    final value = stored.authoredPayload;
    final formula = stored.authoredActualType == skir.formulaUse
        ? stored
        : stored.authoredField("formula");
    if (formula?.authoredField("source")?.authoredString
        case final expression?) {
      return expression;
    }
    return switch (value) {
      skir.DataValue.unfilled => "Not filled in yet",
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
      ) => value.items.length == 1 ? "1 item" : "${value.items.length} items",
      skir.DataValue_mapValueWrapper(:final value) =>
        value.rows.length == 1 ? "1 entry" : "${value.rows.length} entries",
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

  @override
  Widget build(BuildContext context) {
    final quiet = helperTextStyleOf(context).resolve({});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Text(field.label, style: context.theme.textTheme.labelMedium),
        Well(
          reacts: false,
          child: Padding(
            padding: EdgeInsets.all(context.spacing.space3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space3,
              children: [
                for (final layer in field.layers) _layer(context, layer, quiet),
              ],
            ),
          ),
        ),
        if (field.layers.length > 1)
          Text("The top one that applies has the last word.", style: quiet),
      ],
    );
  }

  Widget _layer(
    BuildContext context,
    skir.InspectorLayer layer,
    TextStyle quiet,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        field.summary(document, layer.value),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: context.theme.textTheme.bodyMedium,
      ),
      if (layer.during case final during?)
        FormulaWords(
          "While ${field.summary(document, during)}",
          style: quiet,
          maxLines: 3,
        ),
      if (layer.at?.resource case final id? when id != subject)
        _SourceLink(
          label: switch (layer.book) {
            final book? => "${document.nameOf(id)} in ${document.nameOf(book)}",
            null => document.nameOf(id),
          },
          field: field.label,
          onPressed: openResource == null ? null : () => openResource!(id),
        )
      else
        Text("What is saved, or this default", style: quiet),
    ],
  );
}

/// Where a value comes from, which goes there when it can be opened.
class _SourceLink extends StatelessWidget {
  const _SourceLink({
    required this.label,
    required this.field,
    required this.onPressed,
    this.focusNode,
  });

  final String label;

  /// The name of the field that the value is for.
  final String field;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final linked = onPressed != null;
    final text = Text(
      label,
      overflow: TextOverflow.ellipsis,
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: linked
            ? context.colors.contentPrimary
            : Surface.secondaryForegroundOf(context),
      ),
    );
    if (!linked) return text;
    return Pressable(
      focusNode: focusNode,
      tooltip: "Go to where $field is set",
      radius: 4,
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space1,
        children: [
          Flexible(child: text),
          const Icon(Icons.arrow_outward_rounded, size: 14),
        ],
      ),
    );
  }
}

/// Fields that belong together, which stay closed until someone needs them.
final class _FoldedFields extends HookWidget {
  const _FoldedFields({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final open = useState(false);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open.value,
          child: Pressable(
            onPressed: () => open.value = !open.value,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: controlHeight),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: context.theme.textTheme.labelMedium,
                    ),
                  ),
                  AnimatedRotation(
                    turns: open.value ? 0.5 : 0,
                    duration: motion,
                    child: const Icon(Icons.expand_more_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ),
        ),
        ChangingSize(
          duration: motion,
          alignment: Alignment.topLeft,
          child: open.value
              ? Padding(
                  padding: EdgeInsets.only(top: context.spacing.space2),
                  child: child,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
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
    if (layer == null) return "Not set anywhere";
    final id = layer.at?.resource;
    if (id == null) return "The standard value";
    if (id == section.local) return "Set here";
    final record = binding.document.resource(id);
    return record == null
        ? "From a shared configuration"
        : "From ${binding.document.catalog.appearanceOf(record).name}";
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
        child: Button.icon(
          focusNode: focus,
          size: ButtonSize.small,
          label: tooltip,
          icon: Icon(icon),
          onPressed: enabled && !pending ? onPressed : null,
        ),
      );
    }

    Widget origin(skir.InspectorLayer layer, {FocusNode? focus}) => _SourceLink(
      label: source(layer),
      field: field.label,
      focusNode: focus,
      onPressed: _links(layer) ? () => openResource!(layer.at!.resource) : null,
    );

    final others = field.layers.skip(1).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Text(field.label, style: theme.textTheme.labelMedium),
        Well(
          enabled: editable,
          reacts: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: controlHeight),
            child: Row(
              children: [
                SizedBox(width: context.spacing.space3),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: context.spacing.space1,
                    ),
                    // A value from elsewhere is quieter than one set here.
                    child: Text(
                      field.summary(binding.document, first?.value),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: local
                            ? null
                            : Surface.secondaryForegroundOf(context),
                      ),
                    ),
                  ),
                ),
                if (resettable)
                  action(
                    focus: reset,
                    tooltip: local
                        ? "Stop setting ${field.label} here"
                        : "Keep this ${field.label} here",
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
                        ? "Change ${field.label}"
                        : "Set ${field.label} here",
                    icon: Icons.edit_outlined,
                    onPressed: () => _edit(context, change),
                  ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            if (first != null)
              Flexible(child: origin(first, focus: originLink)),
            const Spacer(),
            if (others.isNotEmpty)
              Button(
                focusNode: sources,
                label: expanded.value
                    ? "Hide the rest"
                    : others.length == 1
                    ? "1 other value"
                    : "${others.length} other values",
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                onPressed: () => expanded.value = !expanded.value,
              ),
          ],
        ),
        if (expanded.value && others.isNotEmpty) ...[
          Text(
            "Used in this order when nothing above is set",
            style: theme.textTheme.bodySmall?.copyWith(
              color: Surface.secondaryForegroundOf(context),
            ),
          ),
          for (final layer in others)
            Row(
              spacing: context.spacing.space2,
              children: [
                Expanded(
                  child: Text(
                    field.summary(binding.document, layer.value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Flexible(child: origin(layer)),
              ],
            ),
        ],
      ],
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
      await showAdvancedDialog<void>(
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
                        "You changed this value. Set it here first, or cancel, "
                        "and then take it from the server.",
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
                title: Text("${field.label}, only here"),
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
                  Button(
                    label: "Cancel",
                    strength: ButtonStrength.plain,
                    onPressed: sending.value
                        ? null
                        : () => Navigator.pop(dialog),
                  ),
                  Button(
                    label: "Set it here",
                    strength: ButtonStrength.solid,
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
