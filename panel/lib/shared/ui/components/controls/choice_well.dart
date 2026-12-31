import "package:typewriter_panel/typewriter_panel.dart";

/// A field whose value is chosen somewhere else, such as in a search. It reads
/// like the fields around it and opens that place when it is pressed.
class ChoiceWell extends StatelessWidget {
  const ChoiceWell({
    required this.label,
    required this.value,
    required this.onPressed,
    this.placeholder = "Choose",
    this.icon,
    this.trailing,
    super.key,
  });

  /// What is chosen here, for assistive technology.
  final String label;

  /// What was chosen, or null while nothing is.
  final String? value;
  final String placeholder;
  final Widget? icon;

  /// Something of its own at the end, such as a button that empties it.
  final Widget? trailing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final quiet = Surface.secondaryForegroundOf(context);
    return Well(
      enabled: onPressed != null,
      child: Row(
        children: [
          Expanded(
            child: Pressable(
              radius: Well.radius,
              label: "$label: ${value ?? placeholder.toLowerCase()}",
              onPressed: onPressed,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: controlHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space3,
                  ),
                  child: Row(
                    spacing: context.spacing.space2,
                    children: [
                      if (icon case final icon?)
                        IconTheme.merge(
                          data: IconThemeData(size: 18, color: quiet),
                          child: icon,
                        ),
                      Expanded(
                        child: Text(
                          value ?? placeholder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.theme.textTheme.bodyMedium?.copyWith(
                            color: value == null ? quiet : null,
                          ),
                        ),
                      ),
                      const Icon(Icons.unfold_more_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
