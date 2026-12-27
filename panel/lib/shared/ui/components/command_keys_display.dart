import "package:typewriter_panel/typewriter_panel.dart";

/// Shows the keys [command] has right now, one after the other.
class CommandKeysDisplay extends ConsumerWidget {
  const CommandKeysDisplay(
    this.command, {
    this.size = 12,
    this.style = const KeyStyle.solid(),
    super.key,
  });

  final Command command;
  final double size;
  final KeyStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RotatingShortcuts(
    shortcuts: ref.watch(keyBindingsProvider).hintsOf(command),
    size: size,
    style: style,
  );
}

/// Shows every key [command] has right now, side by side.
class CommandKeysList extends ConsumerWidget {
  const CommandKeysList(this.command, {super.key});

  final Command command;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bindings = ref.watch(keyBindingsProvider);
    if (command.keys is NumberKeys) {
      final chords = bindings.chordsOf(command);
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          ShortcutDisplay(shortcut: chords.first.shown),
          const Text("to"),
          LogicalKeyBoardDisplay(keyBoardKey: chords.last.key),
        ],
      );
    }
    final hints = bindings.hintsOf(command);
    if (hints.isEmpty) {
      return Text(
        "No key",
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: context.colors.contentSecondary),
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: context.spacing.space4,
      runSpacing: context.spacing.space2,
      children: [for (final hint in hints) ShortcutDisplay(shortcut: hint)],
    );
  }
}
