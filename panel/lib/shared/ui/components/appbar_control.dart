import "package:typewriter_panel/typewriter_panel.dart";

/// Presents one app bar action without replacing its focus owner on resize.
///
/// The feature owns the command, popup, and status. The control shortens its
/// decorative content when the layout assigns a compact width. [preferredWidth]
/// reserves a wide presentation for controls such as primary search.
class AppBarControl extends StatelessWidget {
  const AppBarControl({
    required this.contentBuilder,
    required this.onPressed,
    required this.tooltip,
    required this.semanticLabel,
    this.command,
    this.focusNode,
    this.fill,
    this.color,
    this.preferredWidth,
    super.key,
  });

  static const _height = 40.0;

  final Widget Function(BuildContext context, bool compact) contentBuilder;
  final VoidCallback onPressed;
  final String tooltip;

  /// Does the same as pressing it. The tooltip shows its keys.
  final Command? command;
  final String semanticLabel;
  final FocusNode? focusNode;
  final Color? fill;
  final Color? color;
  final double? preferredWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth <= constraints.maxHeight;
      void reveal(bool focused) {
        if (!focused) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Scrollable.ensureVisible(context, alignment: .5);
          }
        });
      }

      return SizedBox(
        width: preferredWidth,
        child: Pressable(
          label: semanticLabel,
          tooltip: tooltip,
          command: command,
          fill: fill,
          color: color,
          focusNode: focusNode,
          onFocusChange: reveal,
          onPressed: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: _height,
              minHeight: _height,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                alignment: preferredWidth == null || compact
                    ? Alignment.center
                    : AlignmentDirectional.centerStart,
                child: contentBuilder(context, compact),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Ordinary app bar decorations, with labels and shortcuts hidden when compact.
class AppBarControlContent extends StatelessWidget {
  const AppBarControlContent({
    required this.icon,
    required this.compact,
    this.label,
    this.shortcut,
    super.key,
  });

  final Widget icon;
  final bool compact;
  final String? label;
  final Widget? shortcut;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      icon,
      if (!compact && label != null)
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(left: context.spacing.space2),
            child: Text(label!, overflow: TextOverflow.ellipsis),
          ),
        ),
      if (!compact && shortcut != null) ...[
        SizedBox(width: context.spacing.space2),
        shortcut!,
      ],
    ],
  );
}
