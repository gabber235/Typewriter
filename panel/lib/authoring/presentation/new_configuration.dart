part of "authored_resource_inspection.dart";

typedef _CreateConfiguration = Future<EditStageResult> Function(
  skir.InspectorSectionId style,
  skir.ConfigurationChange request,
);

/// Creates a shared configuration in two steps: what it configures, then its
/// name and where it applies. Nothing is staged before the last confirmation.
final class _NewConfigurationButton extends StatelessWidget {
  const _NewConfigurationButton({required this.styles, required this.onCreate});

  final Map<skir.InspectorSectionId, String> styles;
  final _CreateConfiguration? onCreate;

  void _create(
    BuildContext context,
    skir.InspectorSectionId style,
    _CreateConfiguration create,
  ) => unawaited(
    showAdvancedDialog<void>(
      context: context,
      builder: (_) => _NewConfigurationDialog(
        title: styles[style]!,
        create: (request) => create(style, request),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ContextMenuRegion(
    enableGestures: false,
    items: [
      for (final MapEntry(key: id, value: label) in styles.entries)
        MenuItem(
          label: label,
          onPressed: switch (onCreate) {
            final create? => () => _create(context, id, create),
            null => null,
          },
        ),
    ],
    builder: (context, menu, _) => Button(
      label: "New shared configuration",
      icon: const Icon(Icons.add),
      strength: ButtonStrength.plain,
      size: ButtonSize.small,
      onPressed: onCreate == null ? null : ContextMenuRegion.onPress(menu),
    ),
  );
}

final class _NewConfigurationDialog extends HookWidget {
  const _NewConfigurationDialog({required this.title, required this.create});

  final String title;
  final Future<EditStageResult> Function(skir.ConfigurationChange) create;

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    useListenable(name);
    final realm = useState<bool?>(null);
    final sending = useState(false);
    final error = useState<String?>(null);
    final scope = realm.value;
    final complete = name.text.trim().isNotEmpty && scope != null;

    Future<void> submit() async {
      if (!complete || sending.value) return;
      sending.value = true;
      final result = await create(
        skir.ConfigurationChange.createNewSet(name: name.text, realm: scope),
      );
      if (!context.mounted) return;
      if (result case EditStageRejected(:final message)) {
        error.value = message;
        sending.value = false;
      } else {
        Navigator.pop(context);
      }
    }

    return PopScope(
      canPop: !sending.value,
      child: AlertDialog(
        title: Text("New shared ${title.toLowerCase()}"),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space3,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    const ExcludeSemantics(child: SectionTitle(title: "Name")),
                    EditorTextField(
                      controller: name,
                      autofocus: true,
                      enabled: !sending.value,
                      semanticLabel: "Name",
                      onSubmitted: (_) => submit(),
                    ),
                  ],
                ),
                RadioList<bool>(
                  selected: scope,
                  enabled: !sending.value,
                  onSelected: (value) => realm.value = value,
                  options: const [
                    RadioOption(
                      value: true,
                      label: Text("Everywhere in this realm"),
                    ),
                    RadioOption(
                      value: false,
                      label: Text("Only in places I choose"),
                      detail: Text(
                        "It does nothing until you add places in its inspector",
                      ),
                    ),
                  ],
                ),
                if (error.value case final message?)
                  Text(
                    message,
                    style: context.theme.textTheme.bodySmall?.copyWith(
                      color: context.colors.contentDanger,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          Button(
            label: "Cancel",
            strength: ButtonStrength.plain,
            onPressed: sending.value ? null : () => Navigator.pop(context),
          ),
          Button(
            label: "Create",
            strength: ButtonStrength.solid,
            onPressed: complete && !sending.value ? submit : null,
          ),
        ],
      ),
    );
  }
}
