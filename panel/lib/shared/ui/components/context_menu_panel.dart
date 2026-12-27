part of "context_menu.dart";

const _menuMargin = 8.0;
const _menuMinWidth = 192.0;
const _menuMaxWidth = 320.0;

/// A submenu may be this narrow when that lets it stand beside its menu.
const _submenuMinWidth = 120.0;

/// Whether the menu that opens right now was asked for with the keyboard.
/// Opening is synchronous, so the opened menu reads it before it is reset.
bool _openingWithKeyboard = false;

enum _MenuPlacement {
  /// Below the trigger, or above it when there is more room.
  below,

  /// Next to the entry that opens it.
  beside,
}

/// Owns one open level: its motion, the focus it borrows, and its overlay.
class _MenuAnchor extends StatefulWidget {
  const _MenuAnchor({
    required this.controller,
    required this.items,
    this.placement = _MenuPlacement.below,
    this.matchWidth = false,
    this.owner,
    this.returnFocus,
    this.onClose,
    this.builder,
    this.child,
    super.key,
  });

  final MenuController controller;
  final List<MenuItem> items;
  final _MenuPlacement placement;
  final bool matchWidth;

  /// The level this one is a submenu of.
  final _MenuAnchorState? owner;

  /// Takes focus back on closing, instead of whatever had it on opening.
  final FocusNode? returnFocus;
  final VoidCallback? onClose;
  final Widget Function(BuildContext, MenuController, Widget?)? builder;
  final Widget? child;

  @override
  State<_MenuAnchor> createState() => _MenuAnchorState();
}

class _MenuAnchorState extends State<_MenuAnchor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;
  final _focus = FocusNode(debugLabel: "Context menu", skipTraversal: true);
  GlobalKey<_MenuPanelState> _panel = GlobalKey();
  late List<MenuItem> _items = widget.items;
  FocusNode? _previousFocus;
  VoidCallback? _hide;
  bool _closing = false;
  bool _highlightFirst = false;

  bool get isOpen => widget.controller.isOpen && !_closing;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 90),
    )..addStatusListener(_motionChanged);
  }

  @override
  void dispose() {
    _motion.dispose();
    _focus.dispose();
    super.dispose();
  }

  void open({required bool highlightFirst}) {
    if (isOpen) {
      if (highlightFirst) _panel.currentState?._moveToFirst();
      return;
    }
    _openingWithKeyboard = highlightFirst;
    try {
      widget.controller.open();
    } finally {
      _openingWithKeyboard = false;
    }
  }

  void _openRequested(Offset? position, VoidCallback show) {
    if (!_focus.hasFocus) {
      _previousFocus = widget.returnFocus ?? FocusManager.instance.primaryFocus;
    }
    _hide = null;
    show();
    setState(() {
      _closing = false;
      _panel = GlobalKey();
      _highlightFirst =
          _openingWithKeyboard ||
          (widget.owner == null && ItemCommands.activate.isPressed);
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      unawaited(_motion.forward(from: 0));
    }
  }

  void _closeRequested(VoidCallback hide) {
    if (!isOpen) return;
    // A menu that closes as a whole returns focus once, from its first level.
    final previous = _previousFocus;
    if (_focus.hasFocus &&
        !(widget.owner?._closing ?? false) &&
        previous?.context != null) {
      previous!.requestFocus();
    }
    setState(() => _closing = true);
    widget.onClose?.call();
    if (MediaQuery.disableAnimationsOf(context) || _motion.isDismissed) {
      _motion.value = 0;
      hide();
    } else {
      _hide = hide;
      unawaited(_motion.reverse());
    }
  }

  void _motionChanged(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !_closing) return;
    final hide = _hide;
    _hide = null;
    hide?.call();
  }

  /// Closes the whole menu, then runs [action] with focus back at the trigger.
  void _choose(VoidCallback action) {
    var root = this;
    while (root.widget.owner != null) {
      root = root.widget.owner!;
    }
    root.widget.controller.close();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        FocusManager.instance.applyFocusChangesIfNeeded();
        action();
      })
      ..ensureVisualUpdate();
  }

  Widget _buildOverlay(BuildContext context, RawMenuOverlayInfo info) {
    final anchor = info.anchorRect;
    final pointer = switch (info.position) {
      final position? => anchor.topLeft + position,
      null => null,
    };
    final padding =
        MediaQuery.paddingOf(context) + MediaQuery.viewInsetsOf(context);

    final panel = CustomSingleChildLayout(
      delegate: _MenuPosition(
        anchor: anchor,
        pointer: pointer,
        placement: widget.placement,
        width: widget.matchWidth ? max(anchor.width, _menuMinWidth) : null,
        maxWidth: max(
          _menuMaxWidth,
          MediaQuery.textScalerOf(context).scale(_menuMaxWidth),
        ),
        margin: padding + const EdgeInsets.all(_menuMargin),
        direction: Directionality.of(context),
      ),
      child: TapRegion(
        groupId: info.tapRegionGroupId,
        onTapOutside: widget.owner == null
            ? (_) => widget.controller.close()
            : null,
        child: MenuSurface(
          child: _MenuPanel(
            key: _panel,
            anchor: this,
            items: _items,
            highlightFirst: _highlightFirst,
          ),
        ),
      ),
    );

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: _closing,
        child: ExcludeSemantics(
          excluding: _closing,
          child: ExcludeFocus(
            excluding: _closing,
            child: FadeTransition(
              opacity: _motion.drive(CurveTween(curve: Curves.easeOut)),
              // Growing around the trigger keeps the motion pointing at it, on
              // whichever side of it the menu found room.
              child: AnimatedBuilder(
                animation: _motion,
                builder: (context, child) => Transform.scale(
                  scale:
                      0.96 +
                      0.04 * Curves.easeOutCubic.transform(_motion.value),
                  origin: pointer ?? anchor.center,
                  alignment: Alignment.topLeft,
                  child: child,
                ),
                child: panel,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The entries stay as they were while the menu fades out.
    if (!_closing) _items = widget.items;
    return RawMenuAnchor(
      controller: widget.controller,
      onOpenRequested: _openRequested,
      onCloseRequested: _closeRequested,
      overlayBuilder: _buildOverlay,
      builder: widget.builder,
      child: widget.child,
    );
  }
}

class _MenuPosition extends SingleChildLayoutDelegate {
  const _MenuPosition({
    required this.anchor,
    required this.pointer,
    required this.placement,
    required this.width,
    required this.maxWidth,
    required this.margin,
    required this.direction,
  });

  static const _gap = 4.0;

  final Rect anchor;
  final Offset? pointer;
  final _MenuPlacement placement;
  final double? width;
  final double maxWidth;
  final EdgeInsets margin;
  final TextDirection direction;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final room = margin.deflateSize(constraints.biggest);
    final widest = min(width ?? maxWidth, max(0.0, room.width));
    final narrowest = switch (placement) {
      _MenuPlacement.below => _menuMinWidth,
      _MenuPlacement.beside => clampDouble(
        _besideRoom(constraints.biggest).roomiest,
        _submenuMinWidth,
        _menuMinWidth,
      ),
    };
    return BoxConstraints(
      minWidth: min(width ?? narrowest, widest),
      maxWidth: widest,
      maxHeight: max(0, room.height),
    );
  }

  static const _besideGap = menuPadding + _gap / 2;

  /// The room on both sides of the entry that opens a submenu.
  ({double left, double right, double roomiest}) _besideRoom(Size size) {
    final room = margin.deflateRect(Offset.zero & size);
    final left = anchor.left - _besideGap - room.left;
    final right = room.right - anchor.right - _besideGap;
    return (left: left, right: right, roomiest: max(left, right));
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final room = margin.deflateRect(Offset.zero & size);
    final leftToRight = direction == TextDirection.ltr;

    final Offset wanted;
    if (pointer case final pointer?) {
      wanted = Offset(
        _side(
          forward: leftToRight,
          after: pointer.dx,
          before: pointer.dx - child.width,
          extent: child.width,
          start: room.left,
          end: room.right,
        ),
        _side(
          forward: true,
          after: pointer.dy,
          before: pointer.dy - child.height,
          extent: child.height,
          start: room.top,
          end: room.bottom,
        ),
      );
    } else {
      switch (placement) {
        case _MenuPlacement.below:
          final under = room.bottom - anchor.bottom - _gap;
          final over = anchor.top - _gap - room.top;
          wanted = Offset(
            leftToRight ? anchor.left : anchor.right - child.width,
            child.height <= under || under >= over
                ? anchor.bottom + _gap
                : anchor.top - _gap - child.height,
          );
        case _MenuPlacement.beside:
          final beside = _besideRoom(size);
          final forward = leftToRight ? beside.right : beside.left;
          // Over the edge of its menu is still better than over the entries
          // below, which a pointer would have to go around.
          final toRight = (forward >= child.width || forward == beside.roomiest)
              ? leftToRight
              : !leftToRight;
          wanted = beside.roomiest >= child.width / 2
              ? Offset(
                  toRight
                      ? anchor.right + _besideGap
                      : anchor.left - _besideGap - child.width,
                  anchor.top - menuPadding,
                )
              // Beside it would hide the whole menu.
              : Offset(anchor.left + menuPadding, anchor.bottom + _gap);
      }
    }
    return Offset(
      wanted.dx.clamp(room.left, max(room.left, room.right - child.width)),
      wanted.dy.clamp(room.top, max(room.top, room.bottom - child.height)),
    );
  }

  /// Picks the preferred side, or the other one when only that one fits.
  double _side({
    required bool forward,
    required double after,
    required double before,
    required double extent,
    required double start,
    required double end,
  }) {
    final fitsAfter = after + extent <= end;
    final fitsBefore = before >= start;
    if (forward) return fitsAfter || !fitsBefore ? after : before;
    return fitsBefore || !fitsAfter ? before : after;
  }

  @override
  bool shouldRelayout(_MenuPosition old) =>
      anchor != old.anchor ||
      pointer != old.pointer ||
      placement != old.placement ||
      width != old.width ||
      maxWidth != old.maxWidth ||
      margin != old.margin ||
      direction != old.direction;
}

class _MenuEntry {
  _MenuEntry(this.item);

  MenuItem item;
  final focus = FocusNode();
  final submenuController = MenuController();
  final submenu = GlobalKey<_MenuAnchorState>();

  /// Holds the entry for as long as the keys that chose it stay down.
  VoidCallback? holdKeys;

  bool get isSubmenu => item is MenuItemSubmenu;
  bool get submenuIsOpen => submenu.currentState?.isOpen ?? false;

  bool get enabled => switch (item) {
    _MenuItem(:final onPressed) => onPressed != null,
    _ => true,
  };

  String get label => switch (item) {
    _MenuItem(:final label) || MenuItemSubmenu(:final label) => label,
    _ => "",
  };
}

/// Shows one level of entries and moves one highlight through them.
///
/// The highlight is the keyboard focus. The pointer moves it too, so there is
/// never a hovered entry next to a focused one.
class _MenuPanel extends StatefulWidget {
  const _MenuPanel({
    required this.anchor,
    required this.items,
    required this.highlightFirst,
    super.key,
  });

  final _MenuAnchorState anchor;
  final List<MenuItem> items;
  final bool highlightFirst;

  @override
  State<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends State<_MenuPanel> {
  static const _submenuDelay = Duration(milliseconds: 90);
  static const _crossingDelay = Duration(milliseconds: 180);
  static const _typingPause = Duration(milliseconds: 700);

  final _scroll = ScrollController();
  final _entries = <_MenuEntry>[];
  Timer? _hover;
  Timer? _typingEnd;

  /// Whether the highlight was last moved with the keyboard.
  bool _byKeys = false;
  String _typed = "";

  @override
  void initState() {
    super.initState();
    _syncEntries();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.anchor.isOpen) return;
      if (widget.highlightFirst) {
        _moveToFirst();
      } else if (widget.anchor.widget.owner == null) {
        widget.anchor._focus.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(_MenuPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncEntries();
  }

  @override
  void dispose() {
    _hover?.cancel();
    _typingEnd?.cancel();
    _scroll.dispose();
    for (final entry in _entries) {
      entry.focus.dispose();
    }
    super.dispose();
  }

  void _syncEntries() {
    final items = _selectable(widget.items).toList();
    for (final (index, item) in items.indexed) {
      if (index < _entries.length) {
        _entries[index].item = item;
      } else {
        _entries.add(_MenuEntry(item)..focus.addListener(_focusChanged));
      }
    }
    while (_entries.length > items.length) {
      _entries.removeLast().focus.dispose();
    }
  }

  Iterable<MenuItem> _selectable(List<MenuItem> items) sync* {
    for (final item in items) {
      switch (item) {
        case MenuItemSection(:final items):
          yield* _selectable(items);
        case MenuItemDivider():
          break;
        default:
          yield item;
      }
    }
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  int get _highlighted => _entries.indexWhere((entry) => entry.focus.hasFocus);

  _MenuEntry? get _openEntry =>
      _entries.firstWhereOrNull((entry) => entry.submenuIsOpen);

  void _highlight(_MenuEntry? entry) {
    _hover?.cancel();
    final open = _openEntry;
    // Closing first lets the new entry win the focus the submenu gives back.
    if (open != null && open != entry) open.submenuController.close();
    (entry?.focus ?? widget.anchor._focus).requestFocus();
  }

  void _moveTo(int index) {
    final entry = _entries[index];
    _byKeys = true;
    _highlight(entry);
    final target = entry.focus.context?.findRenderObject();
    if (target == null || !_scroll.hasClients) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(
        _scroll.position.ensureVisible(target, alignmentPolicy: policy),
      );
    }
  }

  void _moveToFirst() {
    final first = _entries.indexWhere((entry) => entry.enabled);
    if (first >= 0) _moveTo(first);
  }

  void _moveToLast() {
    final last = _entries.lastIndexWhere((entry) => entry.enabled);
    if (last >= 0) _moveTo(last);
  }

  void _step(int by) {
    final from = _highlighted;
    if (from < 0) return by > 0 ? _moveToFirst() : _moveToLast();
    final count = _entries.length;
    for (var step = 1; step <= count; step++) {
      final index = (from + by * step) % count;
      if (_entries[index].enabled) return _moveTo(index);
    }
  }

  void _jumpTo(String character) {
    _typingEnd?.cancel();
    _typingEnd = Timer(_typingPause, () => _typed = "");
    _typed += character.toLowerCase();
    // Repeating one letter walks through the entries that start with it.
    final repeated = _typed.characters.toSet().length == 1;
    final search = repeated ? _typed.characters.first : _typed;
    final from = max(0, _highlighted) + (repeated && _highlighted >= 0 ? 1 : 0);
    for (var step = 0; step < _entries.length; step++) {
      final index = (from + step) % _entries.length;
      final entry = _entries[index];
      if (entry.enabled && entry.label.toLowerCase().startsWith(search)) {
        return _moveTo(index);
      }
    }
  }

  void _activate(_MenuEntry entry, {bool highlightFirst = false}) {
    if (!widget.anchor.isOpen) return;
    switch (entry.item) {
      case MenuItemSubmenu():
        _highlight(entry);
        entry.submenu.currentState?.open(highlightFirst: highlightFirst);
      case _MenuItem(:final onPressed?):
        widget.anchor._choose(onPressed);
      default:
        break;
    }
  }

  /// Does what the keys beside an entry say, here or in a menu this one hangs
  /// from. They work while the menu shows them, not only once it is gone.
  bool _commanded(KeyEvent event, KeyBindings bindings) {
    for (final (index, entry) in _entries.indexed) {
      if (entry.item case _MenuItem(:final command?, :final hold)
          when bindings.read(command, event) != null) {
        if (!entry.enabled) return true;
        _moveTo(index);
        hold == null ? _activate(entry) : entry.holdKeys?.call();
        return true;
      }
    }
    return widget.anchor.widget.owner?._panel.currentState?._commanded(
          event,
          bindings,
        ) ??
        false;
  }

  KeyEventResult _keyPressed(FocusNode node, KeyEvent event) {
    if (!widget.anchor.isOpen) return KeyEventResult.ignored;
    final bindings = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(keyBindingsProvider);
    if (event is KeyDownEvent && _commanded(event, bindings)) {
      return KeyEventResult.handled;
    }
    final next = bindings.read(NavigationCommands.next, event) != null;
    final previous = bindings.read(NavigationCommands.previous, event) != null;
    if (isCombinationHeld && !next && !previous) return KeyEventResult.ignored;
    // Releases and unknown keys stay here too: the page behind the menu must
    // not react while the menu is open.
    if (event is KeyUpEvent) return KeyEventResult.ignored;

    final leftToRight = Directionality.of(context) == TextDirection.ltr;
    final forward = leftToRight
        ? TraversalDirection.right
        : TraversalDirection.left;
    final highlighted = _highlighted;
    final entry = highlighted < 0 ? null : _entries[highlighted];
    final direction = FieldCommands.walkChoices.read(event)?.argument;

    if (next || direction == TraversalDirection.down) {
      _step(1);
    } else if (previous || direction == TraversalDirection.up) {
      _step(-1);
    } else if (FieldCommands.first.read(event) != null) {
      _moveToFirst();
    } else if (FieldCommands.last.read(event) != null) {
      _moveToLast();
    } else if (direction == forward) {
      if (entry != null && entry.isSubmenu) {
        _activate(entry, highlightFirst: true);
      }
    } else if (direction != null) {
      if (widget.anchor.widget.owner != null) {
        widget.anchor.widget.controller.close();
      }
    } else if (event is KeyRepeatEvent) {
      // Holding the key that opened the menu must not choose from it.
      return KeyEventResult.handled;
    } else if (NavigationCommands.dismiss.read(event) != null) {
      widget.anchor.widget.controller.close();
    } else if (ItemCommands.activate.read(event) != null &&
        (_typed.isEmpty || event.character != " ")) {
      if (entry?.item case _MenuItem(hold: _?) when entry!.enabled) {
        entry.holdKeys?.call();
      } else if (entry != null) {
        _activate(entry, highlightFirst: true);
      }
    } else if (event.character case final character?
        when character.isNotEmpty && character.codeUnitAt(0) >= 0x20) {
      _jumpTo(character);
    }
    return KeyEventResult.handled;
  }

  void _hovered(_MenuEntry entry, PointerHoverEvent event) {
    final open = _openEntry;
    if (open != null && open != entry && _headsFor(open, event.delta)) {
      _hover?.cancel();
      _hover = Timer(_crossingDelay, () => _pointAt(entry));
      return;
    }
    if (open == entry) {
      _hover?.cancel();
      // Coming back from the submenu to the entry that opened it.
      if (!entry.focus.hasPrimaryFocus) entry.focus.requestFocus();
      return;
    }
    if (entry.focus.hasFocus &&
        (!entry.isSubmenu || (_hover?.isActive ?? false))) {
      return;
    }
    _pointAt(entry);
  }

  void _pointAt(_MenuEntry entry) {
    if (!mounted || !widget.anchor.isOpen) return;
    _byKeys = false;
    _highlight(entry.enabled ? entry : null);
    if (!entry.isSubmenu) return;
    _hover = Timer(_submenuDelay, () {
      if (mounted && widget.anchor.isOpen && entry.focus.hasFocus) {
        entry.submenu.currentState?.open(highlightFirst: false);
      }
    });
  }

  /// Whether the pointer moves towards the submenu of [entry], so the entries
  /// it crosses on the way must not take over.
  bool _headsFor(_MenuEntry entry, Offset delta) {
    final submenu = entry.submenu.currentState?._panel.currentContext
        ?.findRenderObject();
    final own = context.findRenderObject();
    if (submenu is! RenderBox || own is! RenderBox) return false;
    final side =
        submenu.localToGlobal(submenu.size.center(Offset.zero)).dx -
        own.localToGlobal(own.size.center(Offset.zero)).dx;
    return delta.dx * side > 0 && delta.dy.abs() < delta.dx.abs() * 3;
  }

  void _left(_MenuEntry entry) {
    if (_openEntry == null) _hover?.cancel();
    if (entry.focus.hasPrimaryFocus &&
        !entry.submenuIsOpen &&
        widget.anchor.isOpen) {
      _highlight(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries.iterator;
    return Focus(
      focusNode: widget.anchor._focus,
      includeSemantics: false,
      onKeyEvent: _keyPressed,
      child: MouseRegion(
        // The pointer arrived, so a crossing that was under way is done.
        onEnter: (_) => widget.anchor.context
            .findAncestorStateOfType<_MenuPanelState>()
            ?._hover
            ?.cancel(),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: contextMenuSemanticLabel,
          child: IntrinsicWidth(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.all(menuPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _buildItems(widget.items, entries),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildItems(
    List<MenuItem> items,
    Iterator<_MenuEntry> entries,
  ) => [
    for (final item in items)
      ...switch (item) {
        MenuItemSection(:final label, :final icon, :final color) => [
          if (label != null)
            MenuHeading(label: label, icon: icon, color: color),
          ..._buildItems(item.items, entries),
        ],
        MenuItemDivider() => const [MenuDivider()],
        _ => [_buildEntry((entries..moveNext()).current)],
      },
  ];

  Widget _buildEntry(_MenuEntry entry) {
    final highlighted =
        entry.enabled && (entry.focus.hasFocus || entry.submenuIsOpen);
    final face = _MenuEntryRow(
      entry: entry,
      highlighted: highlighted,
      ring: _byKeys && entry.focus.hasPrimaryFocus,
      reserveIcon: _entries.any(
        (entry) => switch (entry.item) {
          _MenuItem(:final icon) ||
          MenuItemSubmenu(:final icon) => icon != null,
          _ => false,
        },
      ),
      onActivated: () => _activate(entry),
    );
    final row = MouseRegion(
      cursor: entry.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onHover: (event) => _hovered(entry, event),
      onExit: (_) => _left(entry),
      child: switch (entry.item) {
        _MenuItem(:final hold?, :final color) when entry.enabled =>
          _HeldMenuEntry(
            entry: entry,
            hold: hold,
            color: color ?? context.colors.danger,
            highlighted: highlighted,
            onDown: () => _highlight(entry),
            onHeld: () => _activate(entry),
            child: face,
          ),
        _ => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: entry.enabled ? (_) => _highlight(entry) : null,
          onTap: entry.enabled ? () => _activate(entry) : null,
          child: face,
        ),
      },
    );
    return Focus(
      focusNode: entry.focus,
      canRequestFocus: entry.enabled,
      includeSemantics: false,
      child: switch (entry.item) {
        MenuItemSubmenu(:final items) => _MenuAnchor(
          key: entry.submenu,
          controller: entry.submenuController,
          items: items,
          placement: _MenuPlacement.beside,
          owner: widget.anchor,
          returnFocus: entry.focus,
          onClose: _focusChanged,
          child: row,
        ),
        _ => row,
      },
    );
  }
}

/// An entry that acts once a person held it, like a [Button] with a hold.
class _HeldMenuEntry extends HookWidget {
  const _HeldMenuEntry({
    required this.entry,
    required this.hold,
    required this.color,
    required this.highlighted,
    required this.onDown,
    required this.onHeld,
    required this.child,
  });

  final _MenuEntry entry;
  final ButtonHold hold;
  final Color color;
  final bool highlighted;
  final VoidCallback onDown;
  final VoidCallback onHeld;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final lingers = useState(false);
    final gripped = useState(false);
    useEffect(() {
      if (!highlighted) {
        lingers.value = false;
        return null;
      }
      final linger = Timer(PointingPortal.delay, () => lingers.value = true);
      return linger.cancel;
    }, [highlighted]);

    late final HoldClock clock;
    void letGo() {
      if (!clock.gripped) return;
      clock.letGo();
      gripped.value = false;
      lingers.value = true;
    }

    clock = useHoldClock(hold, onHeld: onHeld, onLetGo: letGo);
    entry.holdKeys = () {
      if (clock.heldByKeys) return;
      gripped.value = clock.gripKeys();
      lingers.value = true;
    };
    return HoldHint(
      hold: hold,
      label: entry.label,
      color: color,
      progress: clock.progress,
      spent: kAlwaysDismissedAnimation,
      shown: highlighted && (gripped.value || lingers.value),
      side: CardSide.aside,
      child: HoldDetector(
        onHold: (_) {
          onDown();
          clock.grip();
          gripped.value = true;
        },
        onLetGo: letGo,
        child: AnimatedBuilder(
          animation: clock.progress,
          builder: (context, child) {
            final passed = clock.progress.value;
            return Transform.translate(
              offset: Offset(
                still || !gripped.value ? 0 : hold.weight.shake(passed),
                0,
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(6)),
                child: Stack(
                  children: [
                    child!,
                    Positioned.fill(
                      child: IgnorePointer(
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: hold.weight.filled(passed),
                          child: ColoredBox(
                            color: color.withValues(alpha: 0.32),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          child: child,
        ),
      ),
    );
  }
}

class _MenuEntryRow extends StatelessWidget {
  const _MenuEntryRow({
    required this.entry,
    required this.highlighted,
    required this.ring,
    required this.reserveIcon,
    required this.onActivated,
  });

  final _MenuEntry entry;
  final bool highlighted;
  final bool ring;
  final bool reserveIcon;
  final VoidCallback onActivated;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final (icon, color, checked) = switch (item) {
      _MenuItem(:final icon, :final color, :final checked) => (
        icon,
        color,
        checked,
      ),
      MenuItemSubmenu(:final icon, :final color) => (icon, color, null),
      _ => (null, null, null),
    };
    return Semantics(
      container: true,
      button: true,
      enabled: entry.enabled,
      focusable: entry.enabled,
      focused: entry.focus.hasPrimaryFocus,
      checked: checked,
      expanded: entry.isSubmenu ? entry.submenuIsOpen : null,
      label: entry.label,
      hint: switch (item) {
        _MenuItem(:final hold?) =>
          "${ButtonHold.ask(entry.label)}. ${hold.outcome}",
        _ => null,
      },
      onTap: entry.enabled ? onActivated : null,
      excludeSemantics: true,
      child: MenuRow(
        label: entry.label,
        icon: icon,
        reserveIcon: reserveIcon,
        color: color,
        enabled: entry.enabled,
        highlighted: highlighted,
        ring: ring,
        checked: checked ?? false,
        trailing: switch (item) {
          _MenuItem(:final command?) => Builder(
            builder: (context) => CommandKeysDisplay(
              command,
              size: 11,
              style: KeyStyle.outline(
                foregroundColor: IconTheme.of(context).color,
              ),
            ),
          ),
          MenuItemSubmenu() => Icon(
            Directionality.of(context) == TextDirection.ltr
                ? Icons.chevron_right
                : Icons.chevron_left,
          ),
          _ => null,
        },
      ),
    );
  }
}
