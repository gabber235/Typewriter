import "package:typewriter_panel/typewriter_panel.dart";

part "window_bar.freezed.dart";
part "window_bar.g.dart";

/// Something a person does to the window with a button in its title bar.
@JsonEnum()
enum WindowButton { minimize, maximize, close }

/// How a system shapes the buttons of its windows.
enum WindowButtonLook {
  round(width: 34, edge: 6),
  square(width: 46, edge: 0);

  const WindowButtonLook({required this.width, required this.edge});

  final double width;

  /// The room between the last button and the edge of the window.
  final double edge;

  double roomFor(List<WindowButton> buttons) =>
      buttons.isEmpty ? 0 : buttons.length * width + edge;
}

/// What the window puts in the top bar of the panel, as its system tells it.
@freezed
abstract class WindowControls with _$WindowControls {
  const factory WindowControls({
    /// The room at the left that buttons the system draws itself have taken.
    @Default(0.0) double taken,

    /// The buttons the panel draws at each side, from left to right.
    @Default([]) List<WindowButton> left,
    @Default([]) List<WindowButton> right,
    @Default(WindowButtonLook.round) WindowButtonLook look,
    @Default(false) bool maximized,

    /// Whether the keyboard is in this window.
    @Default(true) bool active,
  }) = _WindowControls;

  const WindowControls._();

  factory WindowControls.fromJson(Map<String, dynamic> json) =>
      _$WindowControlsFromJson(json);

  double get leftRoom => taken + look.roomFor(left);
  double get rightRoom => look.roomFor(right);
}

/// The title bar of a window that has the top of the panel for it.
///
/// Null where the window has a bar of its own, as in a browser, and where it has
/// none, as on a full screen.
@Riverpod(keepAlive: true)
class WindowBar extends _$WindowBar {
  /// How much of the panel is the title bar, which is as high as its app bar.
  static const height = 52.0;

  static const _channel = MethodChannel("typewriter/window_bar");

  static WindowControls? _controls;

  /// Asks the window before the first frame, which would otherwise draw where
  /// its buttons go.
  static Future<void> prepare() async {
    final replaces =
        !kIsWeb &&
        switch (defaultTargetPlatform) {
          TargetPlatform.macOS ||
          TargetPlatform.linux ||
          TargetPlatform.windows => true,
          _ => false,
        };
    _controls = replaces
        ? _read(await _channel.invokeMethod<Object>("controls"))
        : null;
  }

  static WindowControls? _read(Object? told) => told is Map
      ? WindowControls.fromJson(told.cast<String, dynamic>())
      : null;

  @override
  WindowControls? build() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != "controls") return;
      state = _controls = _read(call.arguments);
    });
    ref.onDispose(() => _channel.setMethodCallHandler(null));
    return _controls;
  }

  /// Lets the window follow the pointer that is down now.
  void drag() => _ask("drag");

  /// Does what the user chose for a double click on a title bar.
  void zoom() => _ask("zoom");

  /// Opens the menu of the window where the pointer is. A Mac has none.
  void menu() {
    if (defaultTargetPlatform != TargetPlatform.macOS) _ask("menu");
  }

  void press(WindowButton button) => _ask(button.name);

  void _ask(String what) => unawaited(_channel.invokeMethod<void>(what));
}

/// Moves the window by what [child] shows at its top, and zooms it there with a
/// double click. What is pressed or dragged by itself stays with its own, and so
/// do the buttons of the window.
class WindowBarRegion extends HookConsumerWidget {
  const WindowBarRegion({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = ref.watch(
      windowBarProvider.select(
        (it) => it == null ? null : (left: it.leftRoom, right: it.rightRoom),
      ),
    );
    final first = useRef<({Timer until, Offset at})?>(null);
    useEffect(
      () =>
          () => first.value?.until.cancel(),
      const [],
    );
    bool isInBar(PointerEvent event) {
      if (room == null) return false;
      final Offset(:dx, :dy) = event.localPosition;
      return dy < WindowBar.height &&
          dx >= room.left &&
          dx < context.size!.width - room.right;
    }

    void tap(TapUpDetails details) {
      final before = first.value;
      before?.until.cancel();
      if (before != null &&
          (details.globalPosition - before.at).distance < kDoubleTapSlop) {
        first.value = null;
        ref.read(windowBarProvider.notifier).zoom();
        return;
      }
      first.value = (
        until: Timer(kDoubleTapTimeout, () => first.value = null),
        at: details.globalPosition,
      );
    }

    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        _BarDrag: GestureRecognizerFactoryWithHandlers<_BarDrag>(
          _BarDrag.new,
          (drag) => drag
            ..startsIn = isInBar
            ..onStart = (_) => ref.read(windowBarProvider.notifier).drag(),
        ),
        // Not a recognizer of double taps, which would make every button in the
        // bar wait for a second tap.
        _BarTap: GestureRecognizerFactoryWithHandlers<_BarTap>(
          _BarTap.new,
          (one) => one
            ..startsIn = isInBar
            ..onTapUp = tap
            ..onSecondaryTapUp = (_) =>
                ref.read(windowBarProvider.notifier).menu(),
        ),
      },
      child: child,
    );
  }
}

class _BarDrag extends PanGestureRecognizer {
  late bool Function(PointerEvent event) startsIn;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      startsIn(event) && super.isPointerAllowed(event);

  /// Two fingers on a trackpad hold nothing, and are for the page to scroll by.
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}

class _BarTap extends TapGestureRecognizer {
  late bool Function(PointerEvent event) startsIn;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      startsIn(event) && super.isPointerAllowed(event);
}
