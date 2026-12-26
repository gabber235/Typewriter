import "package:typewriter_panel/typewriter_panel.dart";

enum _OperationButtonVariant { filled, outlined }

/// Renders a shortcut aware loading button for a selection operation.
///
/// The operation supplies shortcut availability. This widget only chooses the
/// visual variant and delegates execution to [onPressed].
class OperationButton extends StatelessWidget {
  const OperationButton.filledIcon({
    required this.operation,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style,
    super.key,
  }) : _variant = _OperationButtonVariant.filled;

  const OperationButton.outlinedIcon({
    required this.operation,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.style,
    super.key,
  }) : _variant = _OperationButtonVariant.outlined;

  /// Operation whose shortcut is shown.
  final ShortcutableOperation operation;
  final Widget icon;
  final Widget label;
  final FutureOr<void> Function()? onPressed;
  final ButtonStyle? style;
  final _OperationButtonVariant _variant;

  @override
  Widget build(BuildContext context) {
    final operationLabel = _OperationButtonLabel(
      command: operation.shortcut.command,
      child: label,
    );

    // A key closes the button off, so it needs less room after it than text.
    final style = (this.style ?? const ButtonStyle()).copyWith(
      padding: WidgetStatePropertyAll(
        EdgeInsetsDirectional.only(
          start: context.spacing.space4,
          end: context.spacing.space3,
          top: context.spacing.space2,
          bottom: context.spacing.space2,
        ),
      ),
    );

    return switch (_variant) {
      _OperationButtonVariant.filled => LoadingButton.filledIcon(
        icon: icon,
        label: operationLabel,
        onPressed: onPressed,
        style: style,
      ),
      _OperationButtonVariant.outlined => LoadingButton.outlinedIcon(
        icon: icon,
        label: operationLabel,
        onPressed: onPressed,
        style: style,
      ),
    };
  }
}

class _OperationButtonLabel extends StatelessWidget {
  const _OperationButtonLabel({required this.command, required this.child});

  final Command command;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
            child: child,
          ),
        ),
        SizedBox(width: context.spacing.space2),
        Builder(
          builder: (context) {
            final foregroundColor = DefaultTextStyle.of(context).style.color;
            return CommandKeysDisplay(
              command,
              style: KeyStyle.outline(foregroundColor: foregroundColor),
            );
          },
        ),
      ],
    );
  }
}
