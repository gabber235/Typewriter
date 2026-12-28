import "package:typewriter_panel/typewriter_panel.dart";

/// Whether fingers are the usual way to reach a control here.
bool get usesTouch => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

/// How high every control is that holds a value, so they line up in a row.
double get controlHeight => usesTouch ? 44 : 36;

/// Where a person is with a control, for one frame of its drawing.
@immutable
final class ControlTouch {
  const ControlTouch({
    required this.reach,
    required this.press,
    required this.ring,
  });

  /// How far the control is reached with the pointer or the keyboard, and how
  /// far it is held down. Both are springs that may pass one.
  final double reach;
  final double press;

  /// Whether the keyboard is on it.
  final bool ring;

  /// How far a piece that pops out does so. Pressing pushes it back.
  double get popped => max(0, reach * (1 - press));
}

/// Makes a drawn control work: pointer, keyboard, touch and screen readers.
///
/// The switch, the checkbox and the radio button only differ in how they look,
/// so they behave exactly the same. With a [label] the whole row belongs to the
/// control, which makes it as easy to hit as it looks.
class ControlDetector extends HookWidget {
  const ControlDetector({
    required this.builder,
    required this.onPressed,
    this.label,
    this.labelLeads = false,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.statesController,
    this.padding,
    this.highlighted,
    this.bounces = true,
    this.fades = true,
    super.key,
  });

  final Widget Function(BuildContext context, ControlTouch touch) builder;

  /// What a click, a tap, Enter or Space does, or null while it is unavailable.
  final VoidCallback? onPressed;
  final Widget? label;

  /// Whether the label stands before the control, which then ends the row.
  final bool labelLeads;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? tooltip;
  final WidgetStatesController? statesController;
  final EdgeInsetsGeometry? padding;

  /// Whether the keyboard is on it, for one of many cells in a grid that owns
  /// the keyboard. Null means that the control takes the keyboard itself.
  final bool? highlighted;

  /// Whether it fades while it is unavailable. Something that is on and only
  /// cannot be turned off would look as if it were off.
  final bool fades;

  /// Whether it swings past its place when reached. Text cannot follow a swing of
  /// less than a pixel, so a control that moves its words does not.
  final bool bounces;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final ownFocus = useState(false);
    final focused = highlighted ?? ownFocus.value;
    final down = useState(false);
    final available = onPressed != null;
    final reach = useSpringTo(
      available && (hovered.value || focused) ? 1 : 0,
      still: still,
      damping: bounces ? 42 : 74,
    );
    final press = useSpringTo(
      available && down.value ? 1 : 0,
      still: still,
      stiffness: 2600,
      damping: 90,
    );
    useEffect(() {
      final states = statesController;
      if (states == null) return null;
      states
        ..update(WidgetState.hovered, hovered.value)
        ..update(WidgetState.focused, focused)
        ..update(WidgetState.pressed, down.value)
        ..update(WidgetState.disabled, !available);
      return null;
    }, [statesController, hovered.value, focused, down.value, available]);

    final control = ListenableBuilder(
      listenable: Listenable.merge([reach.controller, press.controller]),
      builder: (context, _) => builder(
        context,
        ControlTouch(reach: reach.value, press: press.value, ring: focused),
      ),
    );
    final label = this.label;
    final Widget face;
    if (label == null) {
      face = usesTouch && highlighted == null
          ? ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Center(widthFactor: 1, heightFactor: 1, child: control),
            )
          : control;
    } else {
      final text = DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyMedium!
            .copyWith(color: context.colors.contentPrimary),
        child: label,
      );
      face = ConstrainedBox(
        constraints: BoxConstraints(minHeight: usesTouch ? 44 : 32),
        child: Padding(
          padding: padding ?? const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            spacing: 10,
            children: labelLeads
                ? [Expanded(child: text), control]
                : [control, Expanded(child: text)],
          ),
        ),
      );
    }

    final target = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapDown: available ? (_) => down.value = true : null,
      onTapUp: available ? (_) => down.value = false : null,
      onTapCancel: () => down.value = false,
      onTap: onPressed,
      child: Opacity(opacity: available || !fades ? 1 : 0.38, child: face),
    );
    final detector = highlighted == null
        ? FocusableActionDetector(
            enabled: available,
            focusNode: focusNode,
            autofocus: autofocus,
            onShowHoverHighlight: (on) => hovered.value = on,
            onShowFocusHighlight: (on) => ownFocus.value = on,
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
            child: target,
          )
        : MouseRegion(
            cursor: available
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => hovered.value = true,
            onExit: (_) => hovered.value = false,
            child: target,
          );
    return tooltip == null
        ? detector
        : Tooltip(message: tooltip!, child: detector);
  }
}
