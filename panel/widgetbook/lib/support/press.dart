import "package:typewriter_panel/typewriter_panel.dart";

/// How much room the viewport gives a story.
enum StoryWindow {
  desktop,
  compact,
  phone;

  static StoryWindow of(BuildContext context) =>
      switch (MediaQuery.sizeOf(context).width) {
        <= 450 => phone,
        < 1000 => compact,
        _ => desktop,
      };
}

/// The [presses] on something in the sidebar. A phone keeps the sidebar behind
/// a button, which goes first.
List<Press> pressesInSidebar(BuildContext context, List<Press> presses) => [
  if (StoryWindow.of(context) == StoryWindow.phone)
    Press.first<SidebarMenuButton>(),
  ...presses,
];

/// What a story presses for the person looking at it, so what a control opens
/// shows at once.
///
/// It is a real click on the real control: the story waits until the control
/// is there to see and holds still, scrolls to it when it is further down the
/// page, and then presses it.
final class Press {
  /// Presses the control that reads [label], as its text, its title, its
  /// tooltip or its spoken name. It can also rest the mouse there, or keep it
  /// down for what asks to be [held].
  Press.on(
    String label, {
    this.right = false,
    bool rests = false,
    HoldWeight? held,
  }) : name = label,
       _skipped = 0,
       _typed = null,
       _key = null,
       _scroll = null,
       _rest = rests ? 4 : null,
       _holds = held?.time,
       _within = null,
       _matches = ((widget) => switch (widget) {
         Text(:final data, :final textSpan) =>
           (data ?? textSpan?.toPlainText()) == label,
         // The whole row takes the click, not the text in it.
         SearchResultRow(:final title) => title == label,
         Tooltip(:final message) => message == label,
         Semantics(:final properties) => properties.label == label,
         _ => false,
       });

  /// Types [text], a letter at a time, over what the input that has the
  /// keyboard holds.
  Press.typing(String text)
    : name = "an input to type $text in",
      right = false,
      _skipped = 0,
      _typed = text,
      _key = null,
      _scroll = null,
      _rest = null,
      _holds = null,
      _within = null,
      _matches = ((_) => false);

  /// Presses [key] on the keyboard.
  Press.key(LogicalKeyboardKey key)
    : name = "the ${key.keyLabel} key",
      right = false,
      _skipped = 0,
      _typed = null,
      _key = key,
      _scroll = null,
      _rest = null,
      _holds = null,
      _within = null,
      _matches = ((_) => false);

  Press._(
    this.name,
    this._matches,
    this._skipped, {
    this.right = false,
    this._holds,
    this._within,
    this._scroll,
    this._rest,
  }) : _typed = null,
       _key = null;

  /// Turns the mouse wheel over the first [T] on screen, [by] down.
  static Press scrolling<T extends Widget>(double by) =>
      Press._("$T", (widget) => widget is T, 0, scroll: by);

  /// Rests the mouse on the first [T] on screen, [from] its left edge.
  static Press resting<T extends Widget>({required double from}) =>
      Press._("$T", (widget) => widget is T, 0, rest: from);

  /// Presses the first [T] on screen.
  static Press first<T extends Widget>({bool right = false}) =>
      Press._("$T", (widget) => widget is T, 0, right: right);

  /// Holds the button that reads [label] inside of the first [T] on screen
  /// until it is sure, such as in a dialog over a page with the same button.
  static Press holding<T extends Widget>(String label, HoldWeight weight) =>
      Press._(
        label,
        (widget) => widget is Button && widget.label == label,
        0,
        holds: weight.time,
        within: (widget) => widget is T,
      );

  /// Presses each of the first [count] [T]s on screen.
  static List<Press> each<T extends Widget>(int count) => [
    for (var index = 0; index < count; index++)
      Press._("$T ${index + 1}", (widget) => widget is T, index),
  ];

  /// What the story presses.
  final String name;

  /// Whether it presses the right mouse button.
  final bool right;

  final bool Function(Widget widget) _matches;
  final int _skipped;
  final String? _typed;
  final LogicalKeyboardKey? _key;
  final double? _scroll;
  final double? _rest;

  /// How long the mouse stays down, or null for a click.
  final Duration? _holds;
  final bool Function(Widget widget)? _within;

  /// What this presses below [root], or null while it is not on screen.
  Element? _targetIn(Element root) {
    if (_within case final within?) {
      final place = _firstIn(root, within);
      return place == null ? null : _firstIn(place, _matches, skip: _skipped);
    }
    return _firstIn(root, _matches, skip: _skipped);
  }

  static Element? _firstIn(
    Element root,
    bool Function(Widget widget) matches, {
    int skip = 0,
  }) {
    Element? found;
    var toSkip = skip;
    void visit(Element element) {
      if (found != null) return;
      if (matches(element.widget)) {
        final box = element.findRenderObject();
        if (box is RenderBox && box.hasSize && !box.size.isEmpty) {
          if (toSkip == 0) {
            found = element;
          } else {
            toSkip--;
          }
          return;
        }
      }
      element.debugVisitOnstageChildren(visit);
    }

    root.debugVisitOnstageChildren(visit);
    return found;
  }

  /// Whether all that [target] is scrolled past is there already. A list builds
  /// its rows over a few frames, and the wheel stops at the last one.
  bool _reachesIn(Element target) {
    final by = _scroll;
    if (by == null) return true;
    final position = Scrollable.maybeOf(target)?.position;
    return position != null &&
        position.hasContentDimensions &&
        position.maxScrollExtent >= by;
  }
}

/// Makes [presses] in order as soon as [child] can take them.
class PressedAtStart extends StatefulWidget {
  const PressedAtStart({required this.presses, required this.child, super.key});

  final List<Press> presses;
  final Widget child;

  /// Whether a story made [event], and not the person looking at it.
  static bool made(PointerEvent event) =>
      event.device == PressedAtStartState._device;

  /// Whether [context] is inside of a story.
  static bool holds(BuildContext context) =>
      context.findAncestorStateOfType<PressedAtStartState>() != null;

  @override
  State<PressedAtStart> createState() => PressedAtStartState();
}

class PressedAtStartState extends State<PressedAtStart> {
  /// Separates these clicks from the mouse of the person looking.
  static const _device = 0x5709;

  late final _waiting = [...widget.presses];
  Offset? _lastSeen;
  Timer? _release;

  /// How many letters of the text being typed are in the input.
  int _typed = 0;

  /// The presses still to make, because their control is not there yet.
  List<Press> get waiting => List.unmodifiable(_waiting);

  /// Makes [presses] too, once those before them are made.
  void press(List<Press> presses) {
    final idle = _waiting.isEmpty;
    _waiting.addAll(presses);
    if (idle) _checkNextFrame();
  }

  /// Leaves out what is still [waiting], such as when what it was for is gone.
  void stop() {
    _waiting.clear();
    _typed = 0;
    _lastSeen = null;
  }

  @override
  void initState() {
    super.initState();
    _checkNextFrame();
  }

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  void _checkNextFrame() {
    if (_waiting.isEmpty) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _pressWhenReady();
      })
      ..scheduleFrame();
  }

  void _pressWhenReady() {
    if (_waiting.isEmpty) return;
    final press = _waiting.first;
    if (press._typed case final text?) {
      if (_type(text.substring(0, _typed + 1))) _typed++;
      if (_typed == text.length) {
        _waiting.removeAt(0);
        _typed = 0;
      }
      _checkNextFrame();
      return;
    }
    if (press._key case final key?) {
      if (_pressKey(key)) _waiting.removeAt(0);
      _checkNextFrame();
      return;
    }
    final found = press._targetIn(context as Element);
    final target = found?.findRenderObject() as RenderBox?;
    final center = target?.localToGlobal(target.size.center(Offset.zero));
    final holdsStill = center != null && center == _lastSeen;
    _lastSeen = center;
    if (holdsStill && _scrollsTo(found!, center)) {
      _checkNextFrame();
      return;
    }
    if (holdsStill &&
        press._reachesIn(found!) &&
        !_stillAppears(target!, center) &&
        _takesPresses(target, center)) {
      if (press._holds case final time?) {
        _hold(center, time);
        return;
      }
      _waiting.removeAt(0);
      _lastSeen = null;
      if (press._rest case final from?) {
        _hover(target.localToGlobal(Offset(from, target.size.height / 2)));
      } else if (press._scroll case final by?) {
        _scroll(center, by);
      } else {
        _click(center, press.right ? kSecondaryButton : kPrimaryButton);
      }
    }
    _checkNextFrame();
  }

  /// What has the keyboard in this story, or null while that is outside of it,
  /// such as in a knob.
  FocusNode? get _focused {
    final focused = FocusManager.instance.primaryFocus;
    final story = focused?.context
        ?.findAncestorStateOfType<PressedAtStartState>();
    return identical(story, this) ? focused : null;
  }

  /// Makes [text] what the input holds, or returns false while no input of the
  /// story has the keyboard.
  bool _type(String text) {
    final input = _focused?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (input == null) return false;
    input.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );
    return true;
  }

  /// Gives [key] to what has the keyboard in the story, or returns false while
  /// nothing there waits for a key.
  bool _pressKey(LogicalKeyboardKey key) {
    final event = KeyDownEvent(
      logicalKey: key,
      physicalKey: PhysicalKeyboardKey.f24,
      timeStamp: Duration.zero,
    );
    for (var node = _focused; node != null; node = node.parent) {
      final result = node.onKeyEvent?.call(node, event);
      if (result == KeyEventResult.handled) return true;
    }
    return false;
  }

  /// Brings [target] into view when it lies further along what scrolls around
  /// it. Returns whether it had to.
  bool _scrollsTo(Element target, Offset center) {
    final view = Scrollable.maybeOf(target)?.context.findRenderObject();
    if (view is! RenderBox) return false;
    final shown = view.localToGlobal(Offset.zero) & view.size;
    if (shown.contains(center)) return false;
    unawaited(Scrollable.ensureVisible(target, alignment: 0.5));
    return true;
  }

  /// Whether what lies at [position] in [target] still has to grow from
  /// nothing. It has its room by then, and nobody could see or press it.
  bool _stillAppears(RenderBox target, Offset position) {
    var appears = false;
    void visit(RenderObject node) {
      if (appears) return;
      if (node is RenderTransform) {
        final child = node.child;
        if (child != null &&
            child.getTransformTo(node).determinant() == 0 &&
            node.paintBounds.contains(node.globalToLocal(position))) {
          appears = true;
          return;
        }
      }
      node.visitChildrenForSemantics(visit);
    }

    visit(target);
    return appears;
  }

  bool _takesPresses(RenderBox target, Offset position) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hit,
      position,
      View.of(context).viewId,
    );
    return hit.path.any((entry) {
      final hitTarget = entry.target;
      if (hitTarget is! RenderObject) return false;
      for (RenderObject? node = hitTarget; node != null; node = node.parent) {
        if (identical(node, target)) return true;
      }
      return false;
    });
  }

  void _hover(Offset position) => GestureBinding.instance.handlePointerEvent(
    PointerHoverEvent(
      viewId: View.of(context).viewId,
      // Only a mouse rests on something.
      kind: PointerDeviceKind.mouse,
      device: _device,
      position: position,
    ),
  );

  void _scroll(Offset position, double by) =>
      GestureBinding.instance.handlePointerEvent(
        PointerScrollEvent(
          viewId: View.of(context).viewId,
          device: _device,
          position: position,
          scrollDelta: Offset(0, by),
        ),
      );

  void _click(Offset position, int buttons) {
    final pointer = _nextPointer++;
    _down(pointer, position, buttons);
    _up(pointer, position);
  }

  /// Goes on with the next press once the mouse is up again.
  void _hold(Offset position, Duration time) {
    final pointer = _nextPointer++;
    _down(pointer, position, kPrimaryButton);
    // A little longer, since the button counts from its next frame.
    _release = Timer(time + const Duration(milliseconds: 300), () {
      _up(pointer, position);
      _lastSeen = null;
      _waiting.removeAt(0);
      _checkNextFrame();
    });
  }

  void _down(int pointer, Offset position, int buttons) =>
      GestureBinding.instance.handlePointerEvent(
        PointerDownEvent(
          viewId: View.of(context).viewId,
          pointer: pointer,
          device: _device,
          kind: PointerDeviceKind.mouse,
          position: position,
          buttons: buttons,
        ),
      );

  void _up(int pointer, Offset position) {
    final viewId = View.of(context).viewId;
    for (final event in [
      PointerUpEvent(
        viewId: viewId,
        pointer: pointer,
        device: _device,
        kind: PointerDeviceKind.mouse,
        position: position,
      ),
      // The mouse leaves again, so no tooltip or hover stays behind.
      PointerRemovedEvent(
        viewId: viewId,
        device: _device,
        kind: PointerDeviceKind.mouse,
        position: position,
      ),
    ]) {
      GestureBinding.instance.handlePointerEvent(event);
    }
  }

  static int _nextPointer = 0x57090000;

  @override
  Widget build(BuildContext context) => widget.child;
}
