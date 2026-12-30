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

  static const _size = Size(880, 640);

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
    final space = context.spacing;
    final reset = hasCustomKeys
        ? Button(
            label: "Restore all defaults",
            icon: const Icon(Icons.restart_alt_rounded),
            strength: ButtonStrength.plain,
            size: ButtonSize.small,
            hold: const ButtonHold.light(
              "This removes all your custom shortcuts.",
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
    final search = EditorTextField(
      controller: query,
      autofocus: true,
      semanticLabel: "Search shortcuts",
      look: const FieldLook(
        hint: "Search by action or key",
        leading: Icon(Icons.search),
      ),
      keys: FieldKeys(
        typing: [
          ActionShortcut.direction(
            command: SearchCommands.highlightResult,
            priority: 100,
            show: false,
            onDirection: (_, direction) {
              if (direction != TraversalDirection.down) return;
              // Not from the field, which keeps the arrows for its text.
              Actions.invoke(context, DirectionalFocusIntent(direction));
            },
          ),
        ],
      ),
    );
    final closeButton = Button.icon(
      label: "Close",
      command: NavigationCommands.dismiss,
      icon: const Icon(Icons.close_rounded),
      onPressed: close,
    );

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
                final commands = FocusArea(
                  radius: context.shapes.large,
                  child: ChosenArrival(
                    chosen: typed.isEmpty ? chosen.value : null,
                    child: _Commands(
                      // Another group is another page, which starts at its top.
                      key: ValueKey(typed.isEmpty ? chosen.value : "found"),
                      groups: typed.isNotEmpty
                          ? _found(bindings, typed)
                          : beside
                          ? [chosen.value]
                          : commandGroups,
                      typed: typed,
                    ),
                  ),
                );
                if (!beside) {
                  return Padding(
                    padding: EdgeInsets.all(space.space4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: space.space3,
                      children: [
                        Row(
                          children: [
                            Expanded(child: title),
                            closeButton,
                          ],
                        ),
                        search,
                        Expanded(child: commands),
                        ?reset,
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: EdgeInsets.all(space.space4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: space.space5,
                    children: [
                      SizedBox(
                        width: 216,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: space.space3,
                          children: [
                            Container(
                              // In line with the search beside it.
                              height: controlHeight,
                              alignment: Alignment.centerLeft,
                              padding: EdgeInsets.only(left: space.space3),
                              child: title,
                            ),
                            Expanded(
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: FocusArea(
                                  radius: context.shapes.large,
                                  child: SingleChildScrollView(
                                    child: _Groups(
                                      chosen: typed.isEmpty
                                          ? chosen.value
                                          : null,
                                      onChosen: (group) {
                                        query.clear();
                                        chosen.value = group;
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            ?reset,
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: space.space3,
                          children: [
                            Row(
                              spacing: space.space2,
                              children: [
                                Expanded(child: search),
                                closeButton,
                              ],
                            ),
                            Expanded(child: commands),
                          ],
                        ),
                      ),
                    ],
                  ),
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
    bool about(CommandGroup group, CommandSection section, Command command) {
      final text = [
        group.title,
        ?section.title,
        command.label,
        command.description,
        for (final chord in bindings.chordsOf(command)) "$chord",
      ].join(" ").toLowerCase();
      return words.every(text.contains);
    }

    return [
      for (final group in commandGroups)
        if ([
              for (final section in group.sections)
                if (section.commands
                        .where((it) => about(group, section, it))
                        .toList()
                    case final commands when commands.isNotEmpty)
                  CommandSection(commands, title: section.title),
            ]
            case final sections when sections.isNotEmpty)
          CommandGroup(
            title: group.title,
            subtitle: group.subtitle,
            icon: group.icon,
            sections: sections,
          ),
    ];
  }
}

/// The groups to choose from. The keyboard chooses the one it is on. While
/// searching none is chosen.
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
            label: group.title,
            selected: group == chosen,
            onPressed: () => onChosen(group),
            onFocusChange: (focused) {
              if (focused) onChosen(group);
            },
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
    final texts = context.theme.textTheme;
    final quiet = context.colors.contentSecondary;
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(space.space6),
          child: Text(
            "No shortcuts match “$typed”. Try another action or key.",
            textAlign: TextAlign.center,
            style: texts.bodyMedium?.copyWith(color: quiet),
          ),
        ),
      );
    }
    return CustomScrollView(
      primary: false,
      slivers: [
        for (final group in groups)
          SliverPadding(
            // The ring around a row stays clear of the one around the list.
            padding: EdgeInsets.fromLTRB(
              context.isMobile ? 0 : space.space2,
              space.space1,
              context.isMobile ? 0 : space.space2,
              space.space4,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      space.space3,
                      space.space2,
                      space.space3,
                      space.space2,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(group.title, style: texts.titleMedium),
                        ),
                        Text(
                          group.subtitle,
                          style: texts.bodySmall?.copyWith(color: quiet),
                        ),
                      ],
                    ),
                  ),
                ),
                for (final section in group.sections) ...[
                  if (section.title case final title?)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          space.space3,
                          space.space4,
                          space.space3,
                          space.space1,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: texts.labelMedium?.copyWith(color: quiet),
                          ),
                        ),
                      ),
                    ),
                  SliverList.list(
                    children: [
                      for (final command in section.commands)
                        CommandRow(command, key: ValueKey(command.id)),
                    ],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
