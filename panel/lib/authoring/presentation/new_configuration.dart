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

  Future<void> _choose(
    BuildContext context,
    _CreateConfiguration create,
  ) async {
    final style = await showAdvancedDialog<skir.InspectorSectionId>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text("New configuration"),
        children: [
          for (final MapEntry(key: id, value: label) in styles.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, id),
              child: Text(label),
            ),
        ],
      ),
    );
    if (style == null || !context.mounted) return;
    await showAdvancedDialog<void>(
      context: context,
      builder: (_) => _NewConfigurationDialog(
        title: styles[style]!,
        create: (request) => create(style, request),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Button(
    label: "New configuration",
    icon: const Icon(Icons.add),
    strength: ButtonStrength.plain,
    onPressed: switch (onCreate) {
      final create? => () => _choose(context, create),
      null => null,
    },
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
        title: Text("New $title configuration"),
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
                      autofocus: EditorTextFieldAutoFocus.textField,
                      enabled: !sending.value,
                      semanticLabel: "Name",
                      onSubmitted: (_) => submit(),
                    ),
                  ],
                ),
                RadioGroup<bool>(
                  groupValue: scope,
                  onChanged: (value) {
                    if (!sending.value) realm.value = value;
                  },
                  child: const Column(
                    children: [
                      RadioListTile<bool>(
                        value: true,
                        title: Text("Entire realm"),
                      ),
                      RadioListTile<bool>(
                        value: false,
                        title: Text("Selected places"),
                        subtitle: Text(
                          "Applies nowhere until you add places in its inspector",
                        ),
                      ),
                    ],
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
            onPressed: sending.value ? null : () => Navigator.pop(context),
          ),
          Button(
            label: "Create configuration",
            strength: ButtonStrength.solid,
            onPressed: complete && !sending.value ? submit : null,
          ),
        ],
      ),
    );
  }
}
