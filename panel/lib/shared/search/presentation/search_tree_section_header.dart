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
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      borderRadius: context.shapes.largeBorderRadius,
      child: InkWell(
        borderRadius: context.shapes.largeBorderRadius,
        onTap: opened ? null : onToggle,
        child: Padding(
          padding: EdgeInsets.only(
            left: context.spacing.space3 + row.depth * context.spacing.space4,
            right: context.spacing.space3,
            top: context.spacing.space2,
            bottom: context.spacing.space2,
          ),
          child: Row(
            spacing: context.spacing.space2,
            children: [
              if (!opened)
                AnimatedRotation(
                  turns: row.expanded ? 0.25 : 0,
                  duration: 750.ms,
                  curve: ElasticOutCurve(0.4),
                  child: const Icon(Icons.keyboard_arrow_right_rounded),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (row.subtitle != null)
                      Text(
                        row.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              Text(
                "(${row.resultCount})",
                style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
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
