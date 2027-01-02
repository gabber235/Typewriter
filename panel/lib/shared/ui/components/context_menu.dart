import "package:typewriter_panel/typewriter_panel.dart";

part "context_menu.freezed.dart";
part "context_menu_panel.dart";

/// What assistive technology calls an open context menu.
const contextMenuSemanticLabel = "Context menu";

/// Adds the panel's menu to a child widget.
///
/// Secondary click and long press open the menu at the pointer position when
/// [enableGestures] is true. On Apple platforms, a control click opens it;
/// other taps can be delegated through the static [onTapUp] helper's `orElse`
/// callback. Supply [builder] when the child must be built with the menu
/// controller.
///
/// A menu opened without a position hangs from the child, and [matchWidth]
/// makes it as wide as the child. Closing gives keyboard focus back to the
/// control that had it.
class ContextMenuRegion extends HookWidget {
  const ContextMenuRegion({
    required this.items,
    this.enableGestures = true,
    this.controller,
    this.matchWidth = false,
    this.onClose,
    this.child,
    this.builder,
    super.key,
  }) : assert(
         items.length > 0 || builder == null,
         "You cannot have a builder with no items",
       );

  final List<MenuItem> items;
  final bool enableGestures;

  final MenuController? controller;
  final bool matchWidth;

  /// Runs when the menu starts to close, before the chosen entry acts.
  final VoidCallback? onClose;

  final Widget? child;
  final Widget Function(BuildContext, MenuController, Widget?)? builder;

  @override
  Widget build(BuildContext context) {
    // Whoever opens the menu by its own [controller] may only know the entries
    // by then. Its child must not start over when they come.
    if (items.isEmpty && this.controller == null) {
      return child ?? const SizedBox.shrink();
    }

    final controller = this.controller ?? useMenuController();

    final anchor = _MenuAnchor(
      controller: controller,
      items: items,
      matchWidth: matchWidth,
      onClose: onClose,
      builder: builder == null
          ? null
          : (context, controller, child) =>
                _ModeDirections(child: builder!(context, controller, child)),
      child: child == null ? null : _ModeDirections(child: child!),
    );

    final menu = RegisteredActionShortcuts(
      shortcuts: [
        if (items.isNotEmpty)
          ActionShortcut(
            command: ItemCommands.openMenu,
            priority: 0,
            onInvoke: (_) => openWithKeyboard(controller),
          ),
      ],
      child: anchor,
    );

    if (enableGestures) {
      return GestureDetector(
        onSecondaryTapUp: onSecondaryTapUp(controller),
        onLongPressStart: onLongPressStart(controller),
        onTapUp: onTapUp(controller),
        child: menu,
      );
    }

    return menu;
  }

  /// Opens [controller] with its first entry ready for the keyboard.
  static void openWithKeyboard(MenuController controller, {Offset? position}) {
    _openingWithKeyboard = true;
    try {
      controller.open(position: position);
    } finally {
      _openingWithKeyboard = false;
    }
  }

  /// Creates a secondary click handler that opens [controller] at the pointer.
  static void Function(TapUpDetails) onSecondaryTapUp(
    MenuController controller,
  ) {
    return (details) {
      controller.open(position: details.localPosition);
    };
  }

  /// Creates a long press handler that opens [controller] at the pointer.
  static void Function(LongPressStartDetails) onLongPressStart(
    MenuController controller,
  ) {
    return (details) {
      controller.open(position: details.localPosition);
    };
  }

  /// Creates a toggle handler for controls that open the menu themselves.
  static void Function() onPress(MenuController controller) {
    return () {
      if (controller.isOpen) {
        controller.close();
        return;
      }
      controller.open();
    };
  }

  /// Creates a tap handler that applies the platform context menu policy.
  ///
  /// [onContextTap] replaces menu opening on an Apple Control click. It must
  /// resolve the target and open the menu itself if needed.
  static void Function(TapUpDetails) onTapUp(
    MenuController controller, {
    Function(TapUpDetails)? orElse,
    ValueChanged<TapUpDetails>? onContextTap,
  }) {
    return (details) {
      if (controller.isOpen) {
        controller.close();
        return;
      }
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
        case TargetPlatform.fuchsia:
        case TargetPlatform.linux:
        case TargetPlatform.windows:
          // Don't open the menu on these platforms with a Ctrl tap (or a
          // tap).
          orElse?.call(details);
        case TargetPlatform.iOS:
        case TargetPlatform.macOS:
          // Only open the menu on these platforms if the control button is down
          // when the tap occurs.
          if (isControlClick) {
            if (onContextTap != null) {
              onContextTap(details);
            } else {
              controller.open(position: details.localPosition);
            }
          } else {
            orElse?.call(details);
          }
      }
    };
  }
}

/// Keeps the direction keys of the interaction mode working below a
/// [RawMenuAnchor], which binds the arrows to moving the focus for itself.
class _ModeDirections extends ConsumerWidget {
  const _ModeDirections({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(currentInteractionModeProvider);
    final suspended = ref.watch(interactionSuspendedProvider);
    return RegisteredActionShortcuts(
      shortcuts: [
        if (mode is ModeShortcut && !suspended)
          ...mode.getShortcuts().whereType<DirectionActionShortcut>(),
      ],
      child: child,
    );
  }
}

/// Describes one entry, group, submenu, or divider in a [ContextMenuRegion].
///
/// Menu entries invoke [onPressed] when selected. A submenu and section own
/// their nested entries and must contain at least one item.
@freezed
abstract class MenuItem with _$MenuItem {
  @Assert("label != \"\"", "Label must not be empty.")
  /// Creates an actionable menu entry. A null [onPressed] disables it.
  ///
  /// A nonnull [checked] marks the entry as one of several choices.
  const factory MenuItem({
    required String label,

    /// Says more below the label, such as why it is unavailable.
    String? detail,
    Widget? icon,
    Color? color,
    VoidCallback? onPressed,

    /// The command that does the same from the keyboard, to show its keys.
    Command? command,
    bool? checked,

    /// Asks a person to hold the entry, like [Button.hold].
    ButtonHold? hold,
  }) = _MenuItem;

  @Assert("label != \"\"", "Label must not be empty.")
  @Assert("items.length > 0", "Items must not be empty.")
  /// Creates a labeled submenu containing [items].
  const factory MenuItem.submenu({
    required String label,
    required List<MenuItem> items,
    Widget? icon,
    Color? color,
  }) = MenuItemSubmenu;

  @Assert("items.length > 0", "Items must not be empty.")
  @Assert("label == null || label != \"\"", "Label must be null or nonempty.")
  /// Creates a grouped set of entries with an optional heading.
  const factory MenuItem.section({
    required List<MenuItem> items,
    String? label,
    Widget? icon,
    Color? color,
  }) = MenuItemSection;

  /// Creates a visual separator between neighboring entries.
  const factory MenuItem.divider() = MenuItemDivider;
}
