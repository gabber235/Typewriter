import "package:typewriter_panel/typewriter_panel.dart";

enum PopupPresentation { closed, preview, focused }

enum PopupCloseReason {
  dismissed,
  navigated,
  scopeChanged,

  /// Another popup opened and has the keyboard now.
  replaced,
}

/// Controls one popup surface. Preview preserves the editor's keyboard focus.
class AnchoredPopupController extends ChangeNotifier {
  PopupPresentation _presentation = PopupPresentation.closed;
  PopupCloseReason _closeReason = PopupCloseReason.dismissed;
  PopupPresentation get presentation => _presentation;

  void preview() {
    if (_presentation == PopupPresentation.closed) {
      _set(PopupPresentation.preview);
    }
  }

  void openFocused() => _set(PopupPresentation.focused);

  void close({PopupCloseReason reason = PopupCloseReason.dismissed}) {
    _closeReason = reason;
    _set(PopupPresentation.closed);
  }

  void _set(PopupPresentation next) {
    if (_presentation == next) return;
    _presentation = next;
    notifyListeners();
  }
}

/// Owns one anchored surface through preview, focused opening, and dismissal.
///
/// Hover opens a preview. It adds no modal barrier or route history and
/// cannot receive keyboard focus. Click or controller activation promotes the
/// existing content to focused presentation, retaining its scroll and fields.
/// Dismissal restores valid prior focus. Navigation, scope changes and another
/// popup in its place do not.
class AnchoredPopup extends StatefulWidget {
  const AnchoredPopup({
    required this.builder,
    required this.popupBuilder,
    this.controller,
    this.targetAnchor = Alignment.bottomLeft,
    this.popupAnchor = Alignment.topLeft,
    this.maxWidth = 420,
    this.maxHeight = 420,
    this.offset = Offset.zero,
    this.previews = true,
    this.takesFocus = true,
    this.color,
    this.shape,
    super.key,
  });

  final Widget Function(BuildContext context, VoidCallback show) builder;
  final Widget Function(BuildContext context, VoidCallback close) popupBuilder;
  final AnchoredPopupController? controller;
  final Alignment targetAnchor;
  final Alignment popupAnchor;
  final double maxWidth;
  final double maxHeight;
  final Offset offset;

  /// Whether hovering already shows the popup.
  final bool previews;

  /// Whether the keyboard goes into the popup. A field that filters its own
  /// list keeps the keyboard, so nothing covers the page behind the popup
  /// either, and the field closes it itself. The popup then never covers it.
  final bool takesFocus;

  /// Replace the look of the surface.
  final Color? color;
  final OutlinedBorder? shape;

  @override
  State<AnchoredPopup> createState() => _AnchoredPopupState();
}

class _AnchoredPopupState extends State<AnchoredPopup>
    with SingleTickerProviderStateMixin {
  late final _presence = Grows.clock(this)..addStatusListener(_moved);
  final _portal = OverlayPortalController();
  final _focus = FocusScopeNode(
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
  );
  final _entry = FocusNode(debugLabel: "Popup entry", skipTraversal: true);
  late AnchoredPopupController _controller;
  PopupPresentation _presentation = PopupPresentation.closed;
  FocusNode? _previousFocus;
  LocalHistoryEntry? _history;
  Timer? _hoverExit;
  final _side = _PopupSide();

  /// Every popup that shows now.
  static final _open = <_AnchoredPopupState>{};

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? AnchoredPopupController();
    _controller.addListener(_changed);
    FocusManager.instance.addEarlyKeyEventHandler(_dismissPreview);
    if (_controller.presentation != PopupPresentation.closed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _changed();
      });
    }
  }

  @override
  void didUpdateWidget(AnchoredPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == oldWidget.controller) return;
    _controller.removeListener(_changed);
    _retire();
    _presence.value = 0;
    if (oldWidget.controller == null) _controller.dispose();
    _controller = widget.controller ?? AnchoredPopupController();
    _controller.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _changed();
    });
  }

  void _changed() {
    _hoverExit?.cancel();
    final next = _controller.presentation;
    final before = _presentation;
    if (next == before) return;
    if (next == PopupPresentation.closed) {
      final previous = _previousFocus;
      final restore = _controller._closeReason == PopupCloseReason.dismissed;
      if (!restore && _focus.hasFocus) {
        _focus.unfocus(disposition: UnfocusDisposition.scope);
      }
      _retire();
      unawaited(_presence.reverse());
      if (restore && previous?.context != null && previous!.canRequestFocus) {
        previous.requestFocus();
      }
      setState(() {});
      return;
    }
    _presentation = next;
    final inherited = _closeOthers();
    if (next == PopupPresentation.focused && !widget.takesFocus) {
      _side.above = null;
    } else if (next == PopupPresentation.focused) {
      _previousFocus = inherited ?? FocusManager.instance.primaryFocus;
      final route = ModalRoute.of(context);
      if (route != null) {
        _history = LocalHistoryEntry(
          onRemove: () {
            _history = null;
            _controller.close();
          },
          impliesAppBarDismissal: false,
        );
        route.addLocalHistoryEntry(_history!);
      }
      WidgetsBinding.instance.addPostFrameCallback(_takeFocus);
    }
    if (!_portal.isShowing) _portal.show();
    unawaited(_presence.forward());
    setState(() {});
  }

  void _moved(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _portal.isShowing) {
      _portal.hide();
    }
  }

  /// What opens the popup may only be appearing itself, and until it stands
  /// there nothing below it may have the keyboard. So this asks again in the
  /// frames that bring it in.
  ///
  /// Something inside that asks for the keyboard itself gets it after the
  /// frame, so it goes first.
  void _takeFocus(Duration _) => scheduleMicrotask(_takeFocusNow);

  void _takeFocusNow() {
    if (!mounted || _presentation != PopupPresentation.focused) return;
    if (_focus.hasFocus && _focus.focusedChild != null) return;
    if (!_focus.canRequestFocus) {
      WidgetsBinding.instance.addPostFrameCallback(_takeFocus);
      return;
    }
    (_focus.traversalDescendants.firstOrNull ?? _entry).requestFocus();
  }

  /// A preview leaves a moment after the pointer did. Another popup does not
  /// wait for that, or the two would lie over each other.
  ///
  /// A popup that takes the keyboard also closes the one that has it, which a
  /// press outside of its own page does not reach. Both would hold on to the
  /// keyboard and take it from each other in every frame. Returns where that
  /// one would have given the keyboard back to.
  FocusNode? _closeOthers() {
    final around = <_AnchoredPopupState>{this};
    var next = context.findAncestorStateOfType<_AnchoredPopupState>();
    while (next != null) {
      around.add(next);
      next = next.context.findAncestorStateOfType<_AnchoredPopupState>();
    }
    FocusNode? inherited;
    for (final popup in _open.difference(around)) {
      if (popup._presentation == PopupPresentation.preview) {
        popup._controller.close();
      } else if (_holdsKeyboard && popup._holdsKeyboard && !popup._isCovered) {
        inherited = popup._previousFocus;
        popup._controller.close(reason: PopupCloseReason.replaced);
      }
    }
    _open.add(this);
    return inherited;
  }

  bool get _holdsKeyboard =>
      widget.takesFocus && _presentation == PopupPresentation.focused;

  /// Whether something lies over this popup, such as a dialog it opened. It
  /// waits below that.
  bool get _isCovered =>
      PopupFocusHold.routesHolding(context).any((route) => !route.isCurrent);

  void _retire() {
    _open.remove(this);
    _hoverExit?.cancel();
    _previousFocus = null;
    _presentation = PopupPresentation.closed;
    final history = _history;
    _history = null;
    history?.remove();
  }

  void _enter(PointerEnterEvent event) {
    _hoverExit?.cancel();
    if (widget.previews) _controller.preview();
  }

  // Preview leaves focus outside this subtree, so its dismissal must run
  // before the editor handles Escape. Both presentations use the same intent.
  KeyEventResult _dismissPreview(KeyEvent event) {
    final popupContext = _entry.context;
    if (_presentation != PopupPresentation.preview ||
        popupContext == null ||
        event is! KeyDownEvent ||
        NavigationCommands.dismiss.read(event) == null) {
      return KeyEventResult.ignored;
    }
    Actions.invoke(popupContext, const DismissIntent());
    return KeyEventResult.handled;
  }

  void _exit(PointerExitEvent event) {
    if (_presentation != PopupPresentation.preview) return;
    _hoverExit?.cancel();
    _hoverExit = Timer(const Duration(milliseconds: 180), () {
      if (mounted && _presentation == PopupPresentation.preview) {
        _controller.close();
      }
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_dismissPreview);
    _controller.removeListener(_changed);
    _retire();
    _controller.close(reason: PopupCloseReason.scopeChanged);
    if (widget.controller == null) _controller.dispose();
    _presence.dispose();
    _focus.dispose();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    child: MouseRegion(
      onEnter: _enter,
      onExit: _exit,
      child: widget.builder(context, _controller.openFocused),
    ),
    overlayChildBuilder: (context, info) {
      final anchor = MatrixUtils.transformRect(
        info.childPaintTransform,
        Offset.zero & info.childSize,
      );
      final focused =
          widget.takesFocus && _presentation == PopupPresentation.focused;
      final leaving = _presentation == PopupPresentation.closed;
      return Positioned.fill(
        // The barrier blocks the semantics of everything painted before it
        // up to the nearest boundary; this one keeps that inside the popup,
        // which otherwise blanks the whole screen for assistive technology.
        child: Semantics(
          container: true,
          child: Stack(
            children: [
              if (focused)
                ModalBarrier(
                  key: const ValueKey("popup barrier"),
                  onDismiss: _controller.close,
                  semanticsLabel: "Dismiss popup",
                ),
              CustomSingleChildLayout(
                key: const ValueKey("popup content"),
                delegate: _PopupPosition(
                  anchor: anchor,
                  targetAnchor: widget.targetAnchor,
                  popupAnchor: widget.popupAnchor,
                  offset: widget.offset,
                  maxWidth: widget.maxWidth,
                  maxHeight: widget.maxHeight,
                  side: widget.takesFocus ? null : _side,
                ),
                // While it leaves it is only a picture of itself.
                child: IgnorePointer(
                  ignoring: leaving,
                  child: ExcludeSemantics(
                    excluding: leaving,
                    child: MouseRegion(
                      onEnter: _enter,
                      onExit: _exit,
                      child: Listener(
                        onPointerDown: (_) => _controller.openFocused(),
                        child: Grows(
                          presence: _presence,
                          from: () => Grows.placeOf(this.context),
                          child: _surface(focused: focused, leaving: leaving),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _surface({required bool focused, required bool leaving}) =>
      MenuSurface(
        color: widget.color,
        shape: widget.shape,
        child: Material(
          type: MaterialType.transparency,
          child: RegisteredActionShortcuts(
            shortcuts: [
              if (!leaving)
                ActionShortcut(
                  command: NavigationCommands.dismiss,
                  priority: 0,
                  onInvoke: (_) => _controller.close(),
                ),
            ],
            child: PopupFocusHold(
              active: focused,
              child: FocusScope(
                node: _focus,
                canRequestFocus: focused,
                descendantsAreFocusable: focused,
                descendantsAreTraversable: focused,
                autofocus: focused,
                child: Focus(
                  focusNode: _entry,
                  child: Builder(
                    builder: (context) =>
                        widget.popupBuilder(context, _controller.close),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Where a list that changes while it is open hangs. It would jump from one
/// side of its field to the other as it gets shorter.
class _PopupSide {
  bool? above;
}

class _PopupPosition extends SingleChildLayoutDelegate {
  const _PopupPosition({
    required this.anchor,
    required this.targetAnchor,
    required this.popupAnchor,
    required this.offset,
    required this.maxWidth,
    required this.maxHeight,
    this.side,
  });

  /// Keeps the popup on one side of its control, and off the control itself.
  final _PopupSide? side;
  final Rect anchor;
  final Alignment targetAnchor;
  final Alignment popupAnchor;
  final Offset offset;
  final double maxWidth;
  final double maxHeight;
  static const _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(
          min(maxWidth, max(0, constraints.maxWidth - _margin * 2)),
          min(
            maxHeight,
            max(
              0,
              side == null
                  ? constraints.maxHeight - _margin * 2
                  : max(constraints.maxHeight - anchor.bottom, anchor.top) -
                        _margin -
                        offset.dy,
            ),
          ),
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    var position =
        targetAnchor.withinRect(anchor) +
        offset -
        popupAnchor.alongSize(childSize);
    final below = size.height - _margin - anchor.bottom;
    // A popup that hangs below its control goes above it rather than over it.
    final above =
        side?.above ??
        (popupAnchor.y == -1 &&
            targetAnchor.y == 1 &&
            childSize.height + offset.dy > below &&
            anchor.top - _margin >= childSize.height + offset.dy);
    side?.above = above;
    if (above) {
      position = Offset(position.dx, anchor.top - offset.dy - childSize.height);
    }
    return Offset(
      position.dx.clamp(
        _margin,
        max(_margin, size.width - childSize.width - _margin),
      ),
      position.dy.clamp(
        _margin,
        max(_margin, size.height - childSize.height - _margin),
      ),
    );
  }

  @override
  bool shouldRelayout(_PopupPosition oldDelegate) =>
      anchor != oldDelegate.anchor ||
      targetAnchor != oldDelegate.targetAnchor ||
      popupAnchor != oldDelegate.popupAnchor ||
      offset != oldDelegate.offset ||
      maxWidth != oldDelegate.maxWidth ||
      maxHeight != oldDelegate.maxHeight;
}
