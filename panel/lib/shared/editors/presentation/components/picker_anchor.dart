import "package:typewriter_panel/typewriter_panel.dart";

/// How the popup of a picker looks, where that differs from every other.
@immutable
final class PickerPopup {
  const PickerPopup({this.padding, this.color, this.shape, this.constraints});

  final EdgeInsetsGeometry? padding;
  final Color? color;
  final OutlinedBorder? shape;
  final BoxConstraints? constraints;
}

/// What a field knows about the picker that belongs to it.
final class PickerControl {
  const PickerControl._({
    required this.isOpen,
    required this.toggle,
    required this.close,
    required this.button,
  });

  final bool isOpen;
  final VoidCallback toggle;
  final VoidCallback close;

  /// For the button that opens the picker, which has the focus again once the
  /// picker closed.
  final FocusNode button;
}

/// Hangs a picker below a field.
///
/// The picker closes with Escape and with a click outside of both. Every way
/// of closing keeps what was chosen.
class PickerAnchor extends HookWidget {
  const PickerAnchor({
    required this.size,
    required this.picker,
    required this.field,
    this.popup = const PickerPopup(),
    this.onOpen,
    this.onClose,
    super.key,
  });

  /// How wide the picker is, and how high it may become.
  final Size size;
  final PickerPopup popup;
  final Widget Function(BuildContext context, PickerControl control) picker;
  final Widget Function(BuildContext context, PickerControl control) field;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final open = useState(false);
    final button = useFocusNode(debugLabel: "Open picker");
    final group = useMemoized(Object.new);

    void close() {
      if (!open.value) return;
      open.value = false;
      onClose?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (button.canRequestFocus) button.requestFocus();
      });
    }

    void toggle() {
      if (open.value) return close();
      onOpen?.call();
      open.value = true;
    }

    final control = PickerControl._(
      isOpen: open.value,
      toggle: toggle,
      close: close,
      button: button,
    );
    final constraints = popup.constraints ?? const BoxConstraints();
    final width = constraints.constrainWidth(size.width);
    return TapRegion(
      groupId: group,
      onTapOutside: (_) => close(),
      child: AnchoredOverlayPortal(
        visible: open.value,
        config: AnchoredOverlayConfig(
          preferredSide: AnchoredOverlaySide.bottom,
          spacing: 6,
          sharedAxisConstraintMode: SharedAxisConstraintMode.none,
          maxWidth: width,
          maxHeight: constraints.hasBoundedHeight
              ? constraints.maxHeight
              : size.height,
        ),
        overlayBuilder: (context, _) => TapRegion(
          groupId: group,
          child: Actions(
            actions: {
              DismissIntent: CallbackAction<DismissIntent>(
                onInvoke: (_) => close(),
              ),
              CancelIntent: CallbackAction<CancelIntent>(
                onInvoke: (_) => close(),
              ),
            },
            child: SizedBox(width: width, child: picker(context, control)),
          ),
        ),
        child: field(context, control),
      ),
    );
  }
}
