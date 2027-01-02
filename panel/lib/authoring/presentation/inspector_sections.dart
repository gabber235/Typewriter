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
    // A closed tab keeps what it showed, and catches up when it opens.
    final visible = TickerMode.valuesOf(context).enabled;
    final seen = useRef(workspace.workspace.revision);
    if (visible) seen.value = workspace.workspace.revision;
    final revision = seen.value;
    final retry = useState(0);
    final opened = useState(<skir.InspectorSectionId>{});
    final search = useTextEditingController();
    final asked = useValueListenable(search).text.trim();
    final everyUnused = useState(false);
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
    return useMemoized(
      () => _content(
        context,
        latest: latest.value,
        opened: opened.value,
        reveal: reveal,
        conceal: (id) => opened.value = {...opened.value}..remove(id),
        search: search,
        asked: asked,
        everyUnused: everyUnused,
        error: done ? response.error : null,
        done: done,
        retry: () => retry.value++,
      ),
      [
        if (visible) Object() else response,
        opened.value,
        asked,
        everyUnused.value,
        context.theme,
      ],
    );
  }

  /// What [latest] says, or why nothing newer came.
  Widget _content(
    BuildContext context, {
    required List<skir.InspectorSection>? latest,
    required Set<skir.InspectorSectionId> opened,
    required ValueChanged<skir.InspectorSectionId> reveal,
    required ValueChanged<skir.InspectorSectionId> conceal,
    required TextEditingController search,
    required String asked,
    required ValueNotifier<bool> everyUnused,
    required Object? error,
    required bool done,
    required VoidCallback retry,
  }) {
    final all = latest ?? const <skir.InspectorSection>[];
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
    if (error == null && sections.isEmpty && styles.isEmpty) {
      return latest != null && !creationOnly && expand == null
          ? Block(
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  "Nothing that is shared applies to this, so there is "
                  "nothing to configure.",
                  style: helperTextStyleOf(context).resolve({}),
                ),
              ),
            )
          : const SizedBox.shrink();
    }
    final ready = done && error == null;
    _Style look(skir.InspectorSectionId id) => _Style.of(binding.document, id);
    // Few are read at a glance, many are looked up.
    final many = expand == null && sections.length > ChoiceMenu.glance;
    final found = many && asked.isNotEmpty
        ? [
            for (final section in sections)
              if (_says(section, look(section.id), asked)) section,
          ]
        : sections;
    final unused = found
        .where(
          (section) =>
              section.writer == skir.InspectorWriter.configuration &&
              section.sources.isEmpty &&
              !opened.contains(section.id),
        )
        .toList();
    final folded = unused.length > ChoiceMenu.glance && asked.isEmpty;
    final offered = folded && !everyUnused.value
        ? unused.take(_offeredAtFirst).toList()
        : unused;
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
                onPressed: retry,
              ),
            ],
          ),
        if (many)
          EditorTextField(
            controller: search,
            semanticLabel: "Find a configuration",
            look: const FieldLook(
              hint: "Find a configuration",
              leading: Icon(Icons.search_rounded),
            ),
          ),
        if (many && found.isEmpty)
          Block(
            child: Text(
              "No configuration here has “$asked” in it.",
              style: helperTextStyleOf(context).resolve({}),
            ),
          ),
        for (final section in found)
          if (expand != null || !unused.contains(section))
            _SectionGround(
              key: ValueKey(section.id),
              nested: expand != null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: context.spacing.space3,
                children: [
                  if (expand == null)
                    _StyleTitle(
                      look(section.id),
                      end: _endOf(
                        section,
                        look(section.id),
                        ready: ready && !binding.blocked,
                        conceal: () => conceal(section.id),
                      ),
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
          Block(
            room: EdgeInsets.all(context.spacing.space1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final section in offered)
                  _UnusedStyle(
                    key: ValueKey(section.id),
                    style: look(section.id),
                    onPressed: ready ? () => reveal(section.id) : null,
                  ),
                if (folded)
                  _MoreUnused(
                    hidden: unused.length - _offeredAtFirst,
                    open: everyUnused.value,
                    onPressed: () => everyUnused.value = !everyUnused.value,
                  ),
              ],
            ),
          ),
        if (styles.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _NewConfigurationButton(
              styles: {for (final style in styles) style: look(style).name},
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

  static const _offeredAtFirst = 5;

  /// Whether [section] has every word of [asked] in what a person knows it by:
  /// its kind, its values, and where they come from.
  bool _says(skir.InspectorSection section, _Style style, String asked) {
    final document = binding.document;
    final words = [
      style.name,
      style.about,
      for (final field in section.fields) field.label,
      for (final source in section.sources) document.nameOf(source),
    ].join(" ").toLowerCase();
    return asked.toLowerCase().split(RegExp(r"\s+")).every(words.contains);
  }

  /// The way out of [section]: taking away what is set here, or closing it while
  /// nothing is. What comes from elsewhere is not for this place to take away.
  Widget? _endOf(
    skir.InspectorSection section,
    _Style style, {
    required bool ready,
    required VoidCallback conceal,
  }) {
    if (section.writer != skir.InspectorWriter.configuration) return null;
    final use = ConfigurationUse.of(
      binding.document,
      subject: binding.resource,
      section: section,
    );
    if (!use.isEmpty) {
      return _RemoveStyle(
        style: style,
        use: use,
        onRemove: ready
            ? () async {
                final result = await binding.changeConfiguration(
                  commands,
                  section.id,
                  editorRootPath,
                  skir.ConfigurationChange.remove,
                );
                if (result case EditStageRejected(:final message)) {
                  binding.reportStatus(message);
                } else {
                  conceal();
                }
              }
            : null,
      );
    }
    if (section.sources.isNotEmpty || section.local != null) return null;
    return Button.icon(
      size: ButtonSize.small,
      label: "Close ${style.name}",
      icon: const Icon(Icons.close_rounded),
      onPressed: conceal,
    );
  }
}

/// How a kind of configuration presents itself.
@immutable
final class _Style {
  const _Style({required this.name, required this.about, required this.icon});

  factory _Style.of(AuthoringDocument document, skir.InspectorSectionId id) {
    final display = document.catalog.typeDisplay(id.subjectType.definition);
    return _Style(
      name: document
          .typeUseName(skir.TypeUse.wrapNamed(id.subjectType))
          .sentenceCase(),
      about: display?.description.trim() ?? "",
      icon: display?.icon.iconValue,
    );
  }

  final String name;

  /// What it is for, or empty.
  final String about;
  final IconValue? icon;
}

class _StyleTitle extends StatelessWidget {
  const _StyleTitle(this.style, {required this.end});

  final _Style style;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space2,
    children: [
      if (style.icon case final icon?) Icones.value(icon, size: 18),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(style.name, style: context.theme.textTheme.labelLarge),
        ),
      ),
      ?end,
    ],
  );
}

/// Takes everything of one kind that is set here away at once. It tells first
/// what that deletes and what stays.
class _RemoveStyle extends HookWidget {
  const _RemoveStyle({
    required this.style,
    required this.use,
    required this.onRemove,
  });

  final _Style style;
  final ConfigurationUse use;
  final Future<void> Function()? onRemove;

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final focus = useFocusNode();
    final onRemove = this.onRemove;
    return Button.icon(
      size: ButtonSize.small,
      focusNode: focus,
      color: context.colors.danger,
      hold: ButtonHold.light(use.outcome),
      label: "Remove ${style.name} here",
      icon: const Icon(Icons.delete_outline),
      onPressed: onRemove == null || busy.value
          ? null
          : () async {
              // This goes away with what it removes.
              if (focus.hasFocus) focus.previousFocus();
              busy.value = true;
              try {
                await onRemove();
              } finally {
                if (context.mounted) busy.value = false;
              }
            },
    );
  }
}

/// A kind of configuration nothing sets yet. Pressing it opens its values.
class _UnusedStyle extends StatelessWidget {
  const _UnusedStyle({required this.style, required this.onPressed, super.key});

  final _Style style;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    label: "Configure ${style.name}",
    onPressed: onPressed,
    child: Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: Row(
        spacing: context.spacing.space3,
        children: [
          if (style.icon case final icon?) Icones.value(icon, size: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(style.name, style: context.theme.textTheme.labelLarge),
                if (style.about.isNotEmpty)
                  Text(
                    style.about,
                    style: helperTextStyleOf(context).resolve({}),
                  ),
              ],
            ),
          ),
          const Icon(Icons.add_rounded, size: 18),
        ],
      ),
    ),
  );
}

/// Opens the rest of a long list of kinds, or closes it again.
class _MoreUnused extends StatelessWidget {
  const _MoreUnused({
    required this.hidden,
    required this.open,
    required this.onPressed,
  });

  final int hidden;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: open,
    child: Pressable(
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: controlHeight),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  open ? "Show fewer" : "Show $hidden more",
                  style: context.theme.textTheme.labelMedium,
                ),
              ),
              Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    ),
  );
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
    // What can also be a formula keeps its own value one step further in.
    if (stored.authoredField("value") case final held?
        when value is skir.DataValue_recordWrapper &&
            value.value.fields.length == 1) {
      return summary(document, held);
    }
    return switch (value) {
      skir.DataValue.unfilled => "Not filled in yet",
      skir.DataValue.null_ => "None",
      skir.DataValue_stringValueWrapper(:final value) =>
        value.trim().isEmpty ? "Empty text" : value.withoutMarkup.trim(),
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

/// Keeps the focus on [child] while it is only disabled until an answer comes.
class _KeepsFocus extends StatelessWidget {
  const _KeepsFocus({required this.pending, required this.child, super.key});

  final bool pending;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      // Flutter takes focus from a disabled control, except in directional
      // navigation.
      data: pending
          ? media.copyWith(navigationMode: NavigationMode.directional)
          : media,
      child: child,
    );
  }
}

/// One value of a configuration. While it is set elsewhere it tells where, and
/// pressing it sets it here, in the editor every other field of its type has.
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

  String _source(skir.InspectorLayer layer) {
    final id = layer.at?.resource;
    if (id == null) return "Standard";
    final record = binding.document.resource(id);
    if (record == null) return "A shared configuration";
    // One that belongs to a single owner goes by that owner.
    return binding.document.nameOf(layer.owner ?? id);
  }

  /// Where [layer] is set, when that is another resource to go to.
  skir.ResourceId? _elsewhere(skir.InspectorLayer? layer) =>
      switch (layer?.at?.resource) {
        null => null,
        final id when id == section.local => null,
        final id => layer!.owner ?? id,
      };

  /// What setting it here starts with. A formula from elsewhere can read what
  /// is below it there, which is something else here.
  skir.ConfigurationChange get _start {
    final shown = field.layers.firstOrNull;
    if (shown == null) return skir.ConfigurationChange.wrapSet(_nothing);
    if (field.canPin) return skir.ConfigurationChange.wrapPin(shown.value);
    return skir.ConfigurationChange.wrapSet(
      shown.at == null ? shown.value : _nothing,
    );
  }

  static final _nothing = skir.DataValue.unfilled;

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final expanded = useState(false);
    final first = field.layers.firstOrNull;
    final own = section.local != null && first?.at?.resource == section.local
        ? first!.at
        : null;
    final others = field.layers.skip(1).toList();
    final pending = waiting || busy.value;

    final line = useFocusNode();
    final editor = useFocusNode(
      canRequestFocus: false,
      skipTraversal: true,
      debugLabel: "value of ${field.label}",
    );
    final reset = useFocusNode();
    final origin = useFocusNode();
    final more = useFocusNode();
    // The value moves between a line and an editor, and each has its own focus.
    final moving = useRef(false);
    final had = useRef(false)
      ..value =
          moving.value ||
          line.hasFocus ||
          editor.hasFocus ||
          reset.hasFocus ||
          (origin.hasFocus && _elsewhere(first) == null) ||
          (more.hasFocus && others.isEmpty);
    useEffect(() {
      if (!had.value) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        moving.value = false;
        if (own == null) {
          line.requestFocus();
        } else {
          editor.goInside();
        }
      });
      return null;
    }, [own, _elsewhere(first) == null, others.isEmpty]);

    Future<void> change(skir.ConfigurationChange action) async {
      busy.value = true;
      moving.value = true;
      onChange();
      try {
        final result = await binding.changeConfiguration(
          commands,
          section.id,
          field.path,
          action,
        );
        if (result case EditStageRejected(:final message)) {
          moving.value = false;
          binding.reportStatus(message);
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final quiet = helperTextStyleOf(context).resolve({});
    Widget from(skir.InspectorLayer layer, {FocusNode? focus}) => _SourceLink(
      label: _source(layer),
      field: field.label,
      focusNode: focus,
      onPressed: switch (_elsewhere(layer)) {
        final id? when openResource != null => () => openResource!(id),
        _ => null,
      },
    );

    return StepColumn(
      gap: context.spacing.space1,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Row(
            spacing: context.spacing.space2,
            children: [
              Expanded(
                child: Text(
                  field.label,
                  style: context.theme.textTheme.labelMedium,
                ),
              ),
              if (own != null)
                _KeepsFocus(
                  key: ObjectKey(reset),
                  pending: pending,
                  child: Button.icon(
                    focusNode: reset,
                    size: ButtonSize.small,
                    label: "Stop setting ${field.label} here",
                    icon: const Icon(Icons.restart_alt),
                    onPressed: enabled && !pending
                        ? () => change(skir.ConfigurationChange.unset)
                        : null,
                  ),
                )
              else if (first != null)
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: from(first, focus: origin),
                  ),
                ),
            ],
          ),
        ),
        if (own != null)
          Focus(
            focusNode: editor,
            canRequestFocus: false,
            skipTraversal: true,
            child: AuthoredResourceInspection(
              key: ValueKey(own),
              resource: own.resource,
              part: ResourcePart(own.path, name: field.label),
              workspace: binding.workspace,
              commands: commands,
              openResource: openResource,
              conflictShownElsewhere: true,
            ),
          )
        else
          Well(
            reacts: enabled,
            child: _KeepsFocus(
              pending: pending,
              child: Pressable(
                focusNode: line,
                label: "Set ${field.label} here",
                tooltip: "Set ${field.label} here",
                onPressed: enabled && !pending ? () => change(_start) : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: controlHeight),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.space3,
                      vertical: context.spacing.space1,
                    ),
                    child: Row(
                      spacing: context.spacing.space2,
                      children: [
                        Expanded(
                          // A value from elsewhere is quieter than one set here.
                          child: Text(
                            field.summary(binding.document, first?.value),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.theme.textTheme.bodyMedium?.copyWith(
                              color: Surface.secondaryForegroundOf(context),
                            ),
                          ),
                        ),
                        Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Surface.secondaryForegroundOf(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        for (final (index, layer) in others.indexed)
          if (index == 0 || expanded.value)
            Row(
              spacing: context.spacing.space2,
              children: [
                if (index == 0) Text("Otherwise", style: quiet),
                Expanded(
                  child: Text(
                    field.summary(binding.document, layer.value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.theme.textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: from(layer),
                  ),
                ),
              ],
            ),
        if (others.length > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              expanded: expanded.value,
              child: Pressable(
                focusNode: more,
                radius: 4,
                onPressed: () => expanded.value = !expanded.value,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: context.spacing.space1,
                  children: [
                    Text(
                      expanded.value
                          ? "Show less"
                          : others.length == 2
                          ? "1 more below that"
                          : "${others.length - 1} more below that",
                      style: context.theme.textTheme.bodySmall?.copyWith(
                        color: Surface.secondaryForegroundOf(context),
                      ),
                    ),
                    Icon(
                      expanded.value
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 14,
                      color: Surface.secondaryForegroundOf(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
