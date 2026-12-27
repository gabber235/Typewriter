import "package:typewriter_panel/typewriter_panel.dart";

/// What stands below a field: what is wrong with it, or else its help.
class FieldMessage extends StatelessWidget {
  const FieldMessage({
    required this.look,
    this.count,
    this.enabled = true,
    super.key,
  });

  final FieldLook look;

  /// How much of the allowed length is used, such as "12/40".
  final String? count;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    final surface = Surface.colorOf(context);
    final (message, icon, color) = switch (look) {
      FieldLook(:final error?) => (
        error,
        Icons.error_outline,
        context.colors.contentDanger.readableOn(surface),
      ),
      FieldLook(:final warning?) => (
        warning,
        Icons.warning_amber_rounded,
        context.colors.contentWarning.readableOn(surface),
      ),
      FieldLook(:final help?) => (
        help,
        null,
        helperTextStyleOf(context)
            .resolve({if (!enabled) WidgetState.disabled})
            .color,
      ),
      _ => (null, null, null),
    };

    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: message == null && count == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  if (icon != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(icon, size: 14, color: color),
                    ),
                  Expanded(
                    child: message == null
                        ? const SizedBox.shrink()
                        : Semantics(
                            container: true,
                            liveRegion: look.error != null,
                            child: Text(
                              message,
                              style: style.copyWith(color: color),
                            ),
                          ),
                  ),
                  if (count case final count?)
                    Text(
                      count,
                      style: style.copyWith(
                        color: context.colors.contentSecondary,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
