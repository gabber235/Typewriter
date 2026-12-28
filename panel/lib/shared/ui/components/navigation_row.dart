import "package:typewriter_panel/typewriter_panel.dart";

/// One line of the sidebar that a person can press: a link, a way back or a
/// choice. The one that is [selected] carries the highlight of the
/// [GlidingSelection] around it.
class NavigationRow extends StatelessWidget {
  const NavigationRow({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.trailing,
    this.onFocusChange,
    super.key,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;

  /// Told when the keyboard comes to it or leaves it.
  final ValueChanged<bool>? onFocusChange;
  final bool selected;

  /// Stands at the end, such as a count.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Rises(
    child: Pressable(
      selected: selected,
      radius: context.shapes.medium,
      onPressed: onPressed,
      onFocusChange: onFocusChange,
      child: NavigationRowFace(
        icon: icon,
        label: label,
        selected: selected,
        trailing: trailing,
      ),
    ),
  );
}

/// How every line of the sidebar looks, for lines that bring their own
/// gestures.
class NavigationRowFace extends StatelessWidget {
  const NavigationRowFace({
    required this.icon,
    required this.label,
    this.selected = false,
    this.trailing,
    super.key,
  });

  static const height = 36.0;

  /// The square of the icon. Lines without an icon keep their text in line with
  /// the others.
  static const iconSize = 20.0;

  final Widget? icon;
  final String label;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    return SelectionMark(
      on: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: context.spacing.space3,
            end: context.spacing.space2,
          ),
          child: Row(
            children: [
              if (icon case final icon?) ...[
                IconTheme.merge(
                  data: IconThemeData(
                    color: selected ? context.colors.contentBrand : color,
                    size: iconSize,
                  ),
                  child: icon,
                ),
                SizedBox(width: context.spacing.space3),
              ],
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: Theme.of(context).textTheme.labelLarge!.copyWith(
                    color: color,
                    fontVariations: [.weight(selected ? 600 : 500)],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Text(label),
                ),
              ),
              if (trailing case final trailing?) ...[
                SizedBox(width: context.spacing.space2),
                trailing,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
