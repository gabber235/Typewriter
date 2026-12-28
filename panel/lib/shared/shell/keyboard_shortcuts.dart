import "package:typewriter_panel/typewriter_panel.dart";

/// Opens the overview of all keyboard shortcuts.
Future<void> showKeyboardShortcuts(BuildContext context) =>
    showAdvancedDialog<void>(
      context: context,
      builder: (context) => const KeyboardShortcutsDialog(),
    );

/// Every command of the panel with the keys it has right now, one group at a
/// time. Searching looks through all of them, by name, by what they do and by
/// key.
///
/// It only reads [commandGroups] and the key bindings that also install the
/// keys, so it cannot show a key that does something else.
class KeyboardShortcutsDialog extends HookConsumerWidget {
  const KeyboardShortcutsDialog({super.key});

  static const _size = Size(820, 600);

  /// The narrowest dialog that fits the groups beside their commands.
  static const _groupsBeside = 640.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void close() => Navigator.of(context).pop();
    final query = useTextEditingController();
    final typed = useValueListenable(query).text.trim();
    final chosen = useState(commandGroups.first);
    final bindings = ref.watch(keyBindingsProvider);
    final hasCustomKeys = ref.watch(customKeysProvider).isNotEmpty;
    final reset = hasCustomKeys
        ? Button(
            label: "Reset all keys",
            icon: const Icon(Icons.restart_alt_rounded),
            strength: ButtonStrength.plain,
            hold: const ButtonHold.light(
              "Every shortcut gets its default keys again.",
            ),
            onPressed: ref.read(customKeysProvider.notifier).resetAll,
          )
        : null;
    final title = Semantics(
      header: true,
      child: Text(
        "Keyboard shortcuts",
        style: context.theme.textTheme.titleMedium,
      ),
    );
    final search = Row(
      children: [
        Expanded(
          child: FilterField(
            controller: query,
            hint: "Search by name or key",
            autofocus: true,
          ),
        ),
        Button.icon(
          label: "Close",
          command: NavigationCommands.dismiss,
          icon: const Icon(Icons.close_rounded),
          onPressed: close,
        ),
      ],
    );
    final space = context.spacing;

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
      child: Dialog(
        insetPadding: EdgeInsets.all(space.space4),
        child: ConstrainedBox(
          constraints: BoxConstraints.loose(_size),
          child: Surface(
            color: context.colors.surfaceRaised,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final beside = constraints.maxWidth >= _groupsBeside;
                final commands = _Commands(
                  // Another group is another page, which starts at its top.
                  key: ValueKey(typed.isEmpty ? chosen.value : "found"),
                  groups: typed.isNotEmpty
                      ? _found(bindings, typed)
                      : beside
                      ? [chosen.value]
                      : commandGroups,
                  typed: typed,
                );
                if (!beside) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          space.space5,
                          space.space4,
                          space.space4,
                          0,
                        ),
                        child: title,
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          space.space2,
                          space.space2,
                          space.space3,
                          0,
                        ),
                        child: search,
                      ),
                      Expanded(child: commands),
                      if (reset != null)
                        Padding(
                          padding: EdgeInsets.all(space.space3),
                          child: reset,
                        ),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 232,
                      child: Padding(
                        padding: EdgeInsets.all(space.space3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                space.space3,
                                space.space2,
                                0,
                                space.space4,
                              ),
                              child: title,
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                child: _Groups(
                                  chosen: typed.isEmpty ? chosen.value : null,
                                  onChosen: (group) {
                                    query.clear();
                                    chosen.value = group;
                                  },
                                ),
                              ),
                            ),
                            ?reset,
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              0,
                              space.space3,
                              space.space3,
                              0,
                            ),
                            child: search,
                          ),
                          Expanded(child: commands),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The commands [typed] is about, still in their groups.
  static List<CommandGroup> _found(KeyBindings bindings, String typed) {
    final words = typed.toLowerCase().split(RegExp(r"\s+"));
    bool about(CommandGroup group, Command command) {
      final text = [
        group.label,
        command.label,
        command.description,
        ?command.limitLabel,
        for (final chord in bindings.chordsOf(command)) "$chord",
      ].join(" ").toLowerCase();
      return words.every(text.contains);
    }

    return [
      for (final group in commandGroups)
        if (group.commands.where((it) => about(group, it)).toList()
            case final commands when commands.isNotEmpty)
          CommandGroup(group.label, group.icon, commands),
    ];
  }
}

/// The groups to choose from. While searching none is chosen.
class _Groups extends StatelessWidget {
  const _Groups({required this.chosen, required this.onChosen});

  final CommandGroup? chosen;
  final ValueChanged<CommandGroup> onChosen;

  @override
  Widget build(BuildContext context) => GlidingSelection(
    child: Column(
      spacing: context.spacing.space1,
      children: [
        for (final group in commandGroups)
          NavigationRow(
            icon: Icon(group.icon),
            label: group.label,
            selected: group == chosen,
            onPressed: () => onChosen(group),
          ),
      ],
    ),
  );
}

class _Commands extends StatelessWidget {
  const _Commands({required this.groups, required this.typed, super.key});

  final List<CommandGroup> groups;
  final String typed;

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(space.space6),
          child: Text(
            "Nothing matches “$typed”",
            textAlign: TextAlign.center,
            style: context.theme.textTheme.bodyMedium?.copyWith(
              color: context.colors.contentSecondary,
            ),
          ),
        ),
      );
    }
    return CustomScrollView(
      primary: false,
      slivers: [
        for (final group in groups)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(space.space2, 0, space.space3, 0),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      space.space3,
                      space.space4,
                      space.space3,
                      space.space2,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        group.label,
                        style: context.theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                ),
                SliverList.list(
                  children: [
                    for (final command in group.commands)
                      CommandRow(command, key: ValueKey(command.id)),
                  ],
                ),
              ],
            ),
          ),
        SliverGap(space.space4),
      ],
    );
  }
}
