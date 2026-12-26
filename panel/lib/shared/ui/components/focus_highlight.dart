import "package:typewriter_panel/typewriter_panel.dart";

/// Describes whether a focusable owner or one of its descendants is focused.
enum FocusType { none, focus, primaryFocus }

FocusType _primaryFocus(FocusNode node) {
  return node.hasPrimaryFocus ? FocusType.focus : FocusType.none;
}

FocusType _childFocus(FocusNode node) {
  return node.hasFocus ? FocusType.focus : FocusType.none;
}

FocusType _childPrimaryFocus(FocusNode node) {
  return node.hasPrimaryFocus
      ? FocusType.primaryFocus
      : node.hasFocus
      ? FocusType.focus
      : FocusType.none;
}

/// Selects which focus relationship activates a [ManagedFocusHighlight].
enum FocusHighlighting {
  /// Only highlight when it has primary focus, otherwise don't highlight at all.
  onlyPrimary(_primaryFocus),

  /// Highlights this node or its descendants using the same focus style.
  onlyChild(_childFocus),

  /// Highlights when this node or one of its descendants has focus.
  primaryAndChild(_childPrimaryFocus);

  const FocusHighlighting(this.fetchFocusType);

  final FocusType Function(FocusNode) fetchFocusType;

  FocusType call(FocusNode node) => fetchFocusType(node);
}

/// Adds a focus node and a responsive focus ring around [child].
///
/// When no [focusNode] is supplied, the hook owns one for this widget instance.
/// Focus configuration and callbacks are passed through to Flutter's [Focus]
/// widget. Mobile layouts retain focus behavior but omit the visual ring.
class ManagedFocusHighlight extends HookWidget {
  const ManagedFocusHighlight({
    required this.child,
    this.focusNode,
    this.highlighting = FocusHighlighting.onlyPrimary,
    this.borderRadius,
    this.size = 2,
    this.autofocus = false,
    this.canRequestFocus = true,
    this.skipTraversal = false,
    this.descendantsAreFocusable = true,
    this.descendantsAreTraversable = true,
    this.debugLabel,
    this.onFocusChange,
    this.onKeyEvent,
    super.key,
  });
  final Widget child;
  final FocusNode? focusNode;
  final FocusHighlighting highlighting;

  final BorderRadiusGeometry? borderRadius;
  final double size;

  // Forwarded Focus properties for transparency.
  final bool autofocus;
  final bool canRequestFocus;
  final bool skipTraversal;
  final bool descendantsAreFocusable;
  final bool descendantsAreTraversable;
  final String? debugLabel;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final focusNode = this.focusNode ?? useFocusNode();
    final focusType = useState(FocusType.none);

    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      canRequestFocus: canRequestFocus,
      skipTraversal: skipTraversal,
      descendantsAreFocusable: descendantsAreFocusable,
      descendantsAreTraversable: descendantsAreTraversable,
      debugLabel: debugLabel,
      onKeyEvent: onKeyEvent,
      onFocusChange: (hasFocus) {
        focusType.value = highlighting.fetchFocusType(focusNode);
        onFocusChange?.call(hasFocus);
      },
      child: FocusHighlight(
        type: focusType.value,
        borderRadius: borderRadius,
        size: size,
        child: child,
      ),
    );
  }
}

/// Renders a focus ring from an already resolved [FocusType].
///
/// This lower level widget is useful when focus ownership already exists in a
/// parent. It omits the ring on mobile while retaining the child unchanged.
class FocusHighlight extends HookWidget {
  const FocusHighlight({
    required this.child,
    required this.type,
    this.borderRadius,
    this.size = 2,
    super.key,
  });

  final Widget child;
  final FocusType type;
  final BorderRadiusGeometry? borderRadius;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ringless = context.isMobile;
    // Without a ring it still builds the same widgets. The child would start
    // over when the window crosses the breakpoint, and a field in it would no
    // longer receive what is typed.
    return AnimatedContainer(
      duration: ringless ? Duration.zero : 200.ms,
      curve: Curves.fastEaseInToSlowEaseOut,
      clipBehavior: Clip.none,
      decoration: BoxDecoration(
        border: Border.fromBorderSide(
          ringless ? BorderSide.none : focusBorder(context, type, width: size),
        ),
        borderRadius: borderRadius,
      ),
      child: child,
    );
  }

  /// Resolves a border side from the framework focused state.
  ///
  /// Use this when a Material control owns focus state but its decoration must
  /// match the focus ring used by [ManagedFocusHighlight].
  static WidgetStateBorderSide stateBorder(
    BuildContext context, {
    double width = 2.0,
    Color? focusColor,
  }) {
    return WidgetStateBorderSide.resolveWith((states) {
      if (states.contains(WidgetState.focused)) {
        return focusBorder(
          context,
          FocusType.focus,
          width: width,
          focusColor: focusColor,
        );
      }
      return focusBorder(
        context,
        FocusType.none,
        width: width,
        focusColor: focusColor,
      );
    });
  }

  /// Resolves the focus ring color for a known focus relationship.
  static BorderSide focusBorder(
    BuildContext context,
    FocusType type, {
    double width = 2.0,
    Color? focusColor,
  }) {
    return BorderSide(
      color: switch (type) {
        FocusType.none => Colors.transparent,
        FocusType.focus =>
          focusColor?.withValues(alpha: 0.3) ?? context.colors.focusRing,
        FocusType.primaryFocus => context.colors.focusRing,
      },
      width: width,
    );
  }
}
