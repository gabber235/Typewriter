import "package:typewriter_panel/typewriter_panel.dart";

/// Says [message] over [child], with the keys of [command] beside it, so that
/// people learn the keys from the buttons they already use.
class CommandTooltip extends ConsumerWidget {
  const CommandTooltip({
    required this.message,
    required this.child,
    this.command,
    super.key,
  });

  final String message;
  final Command? command;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final command = this.command;
    if (command == null ||
        usesTouch ||
        ref.watch(keyBindingsProvider).hintsOf(command).isEmpty) {
      return Tooltip(message: message, child: child);
    }
    return Tooltip(
      richMessage: TextSpan(
        text: message,
        children: [
          _KeysSpan(
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: context.spacing.space2,
              ),
              child: CommandKeysDisplay(command, size: 10),
            ),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Leaves no mark in the text a screen reader gets, which hears the keys
/// nowhere else in a button either.
final class _KeysSpan extends WidgetSpan {
  const _KeysSpan({required super.child})
    : super(alignment: PlaceholderAlignment.middle);

  @override
  void computeToPlainText(
    StringBuffer buffer, {
    bool includeSemanticsLabels = true,
    bool includePlaceholders = true,
  }) {}
}
