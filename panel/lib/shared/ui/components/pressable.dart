import "package:typewriter_panel/typewriter_panel.dart";

/// A surface with content of its own that a person can press.
///
/// Use a [Button] for anything that is an icon and a label. This is for the
/// rest, such as a status in the app bar. Light falls on it like on everything
/// else that can be pressed.
class Pressable extends HookWidget {
  const Pressable({
    required this.child,
    required this.onPressed,
    this.label,
    this.tooltip,
    this.command,
    this.selected,
    this.fill,
    this.color,
    this.radius = 10,
    this.focusNode,
    this.onFocusChange,
    super.key,
  });

  final Widget child;

  /// The action, or null while it is unavailable.
  final VoidCallback? onPressed;

  /// Replaces what a screen reader makes of [child].
  final String? label;
  final String? tooltip;

  /// Does the same as pressing it. The [tooltip] shows its keys.
  final Command? command;

  /// Whether what it switches is on, or null when it switches nothing.
  final bool? selected;
  final Color? fill;

  /// The color of the text and icons in [child].
  final Color? color;
  final double radius;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    final focused = useState(false);
    final down = useState(false);
    final available = onPressed != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final corners = BorderRadius.circular(radius);
    final content = available
        ? color ?? context.colors.contentPrimary
        : context.colors.contentDisabled;

    final surface = AnimatedScale(
      scale: down.value && !still ? 0.97 : 1,
      duration: const Duration(milliseconds: 90),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: corners,
          border: focused.value
              ? Border.all(color: context.colors.focusRing, width: 2)
              : null,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: corners),
          child: Shine(
            active: available && !down.value,
            borderRadius: corners,
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.labelLarge!
                  .copyWith(color: content),
              child: IconTheme.merge(
                data: IconThemeData(color: content),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );

    // Inside the detector, whose focus then belongs to the same control.
    final spoken = Semantics(
      button: true,
      enabled: available,
      selected: selected,
      label: label,
      excludeSemantics: label != null,
      onTap: onPressed,
      child: surface,
    );
    final pressable = FocusableActionDetector(
      enabled: available,
      focusNode: focusNode,
      onFocusChange: onFocusChange,
      onShowFocusHighlight: (on) => focused.value = on,
      mouseCursor: available
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onPressed?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: available ? (_) => down.value = true : null,
        onTapUp: available ? (_) => down.value = false : null,
        onTapCancel: () => down.value = false,
        onTap: onPressed,
        child: spoken,
      ),
    );
    return Semantics(
      container: true,
      child: tooltip == null
          ? pressable
          : Tooltip(message: tooltip!, command: command, child: pressable),
    );
  }
}
