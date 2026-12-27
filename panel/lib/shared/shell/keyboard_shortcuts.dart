import "package:typewriter_panel/typewriter_panel.dart";

/// Opens the overview of all keyboard shortcuts.
Future<void> showKeyboardShortcuts(BuildContext context) =>
    showAdvancedDialog<void>(
      context: context,
      builder: (context) => const KeyboardShortcutsDialog(),
    );

/// Every command of the panel with the keys it has right now.
///
/// It only reads [commandGroups] and the key bindings that also install the
/// keys, so it cannot show a key that does something else. An opened command
/// explains itself and lets the user change its keys.
class KeyboardShortcutsDialog extends ConsumerWidget {
  const KeyboardShortcutsDialog({super.key});

  /// The narrowest content that fits two columns of groups.
  static const _twoColumns = 720.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void close() => Navigator.of(context).pop();
    final hasCustomKeys = ref.watch(customKeysProvider).isNotEmpty;
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: NavigationCommands.dismiss,
          priority: 99,
          onInvoke: (_) => close(),
          show: false,
        ),
        // The key that opens the overview would otherwise open a second one.
        ActionShortcut(
          command: GeneralCommands.showShortcuts,
          priority: 99,
          onInvoke: (_) => close(),
          show: false,
        ),
      ],
      child: AlertDialog(
        title: Row(
          children: [
            const Expanded(child: Text("Keyboard shortcuts")),
            Button.icon(
              label: "Close",
              command: NavigationCommands.dismiss,
              icon: const Icon(Icons.close_rounded),
              onPressed: close,
            ),
          ],
        ),
        actions: [
          if (hasCustomKeys)
            Button(
              label: "Reset all keys",
              icon: const Icon(Icons.restart_alt_rounded),
              strength: ButtonStrength.plain,
              onPressed: () => showConfirmationDialogue(
                context: context,
                title: "Reset all keys?",
                content: "Every shortcut gets its default keys again.",
                confirmText: "Reset",
                confirmIcon: Fa6Solid.arrow_rotate_left,
                onConfirm: ref.read(customKeysProvider.notifier).resetAll,
              ),
            ),
        ],
        content: SizedBox(
          width: 920,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final split = constraints.maxWidth >= _twoColumns
                  ? _balancedSplit()
                  : commandGroups.length;
              Widget column(Iterable<CommandGroup> groups) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: context.spacing.space5,
                children: [
                  for (final group in groups)
                    _CommandGroupSection(
                      group,
                      autofocus: group == commandGroups.first,
                    ),
                ],
              );
              return SingleChildScrollView(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: context.spacing.space6,
                  children: [
                    Expanded(child: column(commandGroups.take(split))),
                    if (split < commandGroups.length)
                      Expanded(child: column(commandGroups.skip(split))),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// How many groups the first column gets for columns of about equal length.
  static int _balancedSplit() {
    var best = commandGroups.length;
    var bestDifference = allCommands.length;
    var rows = 0;
    for (final (index, group) in commandGroups.indexed) {
      rows += group.commands.length;
      final difference = (allCommands.length - 2 * rows).abs();
      if (difference < bestDifference) {
        best = index + 1;
        bestDifference = difference;
      }
    }
    return best;
  }
}

class _CommandGroupSection extends StatelessWidget {
  const _CommandGroupSection(this.group, {required this.autofocus});

  final CommandGroup group;

  /// Whether the first command takes the focus when the overview opens.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final entered = {
      for (final command in group.commands)
        if (command is EnterModeCommand) command.mode,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space2,
            vertical: context.spacing.space1,
          ),
          child: Semantics(
            header: true,
            child: Text(
              group.label,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
        for (final (index, command) in group.commands.indexed)
          _CommandRow(
            command,
            autofocus: autofocus && index == 0,
            // The keys inside a mode belong to the command that starts it.
            nested: command is ModeCommand && entered.contains(command.mode),
          ),
      ],
    );
  }
}

/// One command. Pressing it shows or hides what the command does and the
/// controls to change its keys.
class _CommandRow extends HookWidget {
  const _CommandRow(
    this.command, {
    required this.nested,
    required this.autofocus,
  });

  final Command command;
  final bool nested;
  final bool autofocus;

  /// The narrowest row that fits the keys beside the name.
  static const _keysBeside = 320.0;

  @override
  Widget build(BuildContext context) {
    final explained = useState(false);
    final texts = Theme.of(context).textTheme;
    final quiet = context.colors.contentSecondary;
    final limit = nested ? null : command.limitLabel;
    final header = Semantics(
      expanded: explained.value,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          autofocus: autofocus,
          borderRadius: context.shapes.mediumBorderRadius,
          onTap: () => explained.value = !explained.value,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              context.spacing.space2 + (nested ? context.spacing.space5 : 0),
              context.spacing.space2,
              context.spacing.space2,
              context.spacing.space2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space1,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final name = Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: context.spacing.space2,
                      children: [
                        Flexible(child: Text(command.label)),
                        Icon(
                          Icons.help_outline_rounded,
                          size: 14,
                          color: explained.value
                              ? Theme.of(context).colorScheme.primary
                              : quiet,
                        ),
                      ],
                    );
                    final keys = CommandKeysList(command);
                    if (constraints.maxWidth < _keysBeside) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: context.spacing.space2,
                        children: [name, keys],
                      );
                    }
                    return Row(
                      spacing: context.spacing.space3,
                      children: [
                        Expanded(child: name),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.6,
                          ),
                          child: keys,
                        ),
                      ],
                    );
                  },
                ),
                if (limit != null)
                  Text(limit, style: texts.labelSmall?.copyWith(color: quiet)),
              ],
            ),
          ),
        ),
      ),
    );
    if (!explained.value) return header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: EdgeInsets.fromLTRB(
            context.spacing.space2 + (nested ? context.spacing.space5 : 0),
            0,
            context.spacing.space2,
            context.spacing.space3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space2,
            children: [
              Text(
                command.description,
                style: texts.bodySmall?.copyWith(color: quiet),
              ),
              CommandKeysEditor(command),
            ],
          ),
        ),
      ],
    );
  }
}
