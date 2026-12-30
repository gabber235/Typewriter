import "package:typewriter_panel/typewriter_panel.dart";

/// Something in the app bar that needs a person now, in the color of how much.
///
/// It tells one thing in a word or two. With nothing to tell it should not be
/// there, see [ElasticSwitcher]. Another [label] is typed over the old one, and
/// waves while the work it names runs.
class StatusButton extends StatelessWidget {
  const StatusButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
    this.tooltip,
    this.command,
    this.working = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  /// Says what opens. The label stands in for it.
  final String? tooltip;

  /// Does the same as pressing it. The tooltip shows its keys.
  final Command? command;

  /// Whether what the label names still runs.
  final bool working;

  @override
  Widget build(BuildContext context) {
    final fill = Color.alphaBlend(
      color.withValues(alpha: context.isDarkMode ? 0.2 : 0.16),
      context.colors.surfaceRaised,
    );
    final content = color.readableOn(fill);
    return Semantics(
      liveRegion: true,
      child: AppBarControl(
        tooltip: tooltip ?? label,
        command: command,
        semanticLabel: label,
        fill: fill,
        color: content,
        onPressed: onPressed,
        contentBuilder: (context, compact) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElasticMessageSwitcher(
              child: Icon(icon, key: ValueKey(icon), size: 18),
            ),
            if (!compact) ...[
              SizedBox(width: context.spacing.space2),
              Flexible(
                child: ButtonLabel(
                  text: label,
                  rippling: working,
                  style: context.theme.textTheme.labelLarge!.copyWith(
                    color: content,
                  ),
                ),
              ),
              SizedBox(width: context.spacing.space1),
            ],
          ],
        ),
      ),
    );
  }
}
