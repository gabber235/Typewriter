import "package:typewriter_panel/typewriter_panel.dart";

/// Renders a section row and delegates expansion changes to [onToggle].
///
/// [row] is already a presentation projection. Its count includes descendant
/// results even when the section is collapsed, while [row.expanded] controls
/// only the visible descendant rows and chevron.
///
/// With [onOpenChanged] the header has a control that shows only this section,
/// and while [opened] brings the other groups back. It is one control in one
/// place, so the keyboard focus stays on it.
class SearchTreeSectionHeader extends StatelessWidget {
  const SearchTreeSectionHeader({
    required this.row,
    required this.onToggle,
    this.opened = false,
    this.onOpenChanged,
    super.key,
  });

  final SearchTreeSectionRow row;
  final VoidCallback onToggle;

  /// Whether this section is shown on its own, and so cannot be collapsed.
  final bool opened;
  final VoidCallback? onOpenChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.labelMedium?.copyWith(
      color: context.colors.contentSecondary,
      fontSize: 13,
      height: 1.3,
    );
    return Material(
      // Pinned over the results, so it covers them with their own surface.
      color: Surface.colorOf(context),
      child: InkWell(
        borderRadius: context.shapes.smallBorderRadius,
        onTap: opened ? null : onToggle,
        child: Padding(
          padding: EdgeInsets.only(
            left: 6 + row.depth * context.spacing.space4,
            right: 6,
            top: row.topLevel ? 10 : 6,
            bottom: 6,
          ),
          child: Row(
            spacing: context.spacing.space2,
            children: [
              if (!opened)
                AnimatedRotation(
                  turns: row.expanded ? 0.25 : 0,
                  duration: 180.ms,
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: context.colors.contentSecondary,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: context.spacing.space2,
                      children: [
                        Flexible(
                          child: Text(
                            row.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: quiet?.copyWith(
                              fontVariations: const [FontVariation.weight(600)],
                            ),
                          ),
                        ),
                        Text("${row.resultCount}", style: quiet),
                      ],
                    ),
                    if (row.subtitle case final subtitle?)
                      Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (onOpenChanged != null)
                IconButton(
                  tooltip: opened
                      ? "Back to all results"
                      : "Show only ${row.title}",
                  onPressed: onOpenChanged,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: Icon(
                    opened
                        ? Icons.close_fullscreen_rounded
                        : Icons.open_in_full_rounded,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
