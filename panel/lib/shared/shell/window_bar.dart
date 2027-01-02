import "package:typewriter_panel/typewriter_panel.dart";

part "window_bar.g.dart";

/// Where the buttons of the window end, in a window that has the top of the panel
/// for its title bar.
///
/// Null where the window has a bar of its own, as in a browser, and where it has
/// none, as on a full screen.
@Riverpod(keepAlive: true)
class WindowBar extends _$WindowBar {
  /// How much of the panel is the title bar, which is as high as its app bar.
  static const height = 52.0;

  static const _channel = MethodChannel("typewriter/window_bar");

  @override
  double? build() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return null;
    _channel.setMethodCallHandler((call) async {
      if (call.method == "controls") state = call.arguments as double?;
    });
    ref.onDispose(() => _channel.setMethodCallHandler(null));
    unawaited(_ask());
    return null;
  }

  Future<void> _ask() async {
    final controls = await _channel.invokeMethod<double>("controls");
    if (ref.mounted) state = controls;
  }

  /// Lets the window follow the pointer that is down now.
  void drag() => unawaited(_channel.invokeMethod<void>("drag"));

  /// Does what the user chose for a double click on a title bar.
  void zoom() => unawaited(_channel.invokeMethod<void>("zoom"));
}

/// Moves the window by what [child] shows at its top, and zooms it there with a
/// double click. What is pressed or dragged by itself stays with its own.
class WindowBarRegion extends HookConsumerWidget {
  const WindowBarRegion({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasBar = ref.watch(windowBarProvider.select((it) => it != null));
    final first = useRef<({Timer until, Offset at})?>(null);
    useEffect(
      () =>
          () => first.value?.until.cancel(),
      const [],
    );
    bool isInBar(PointerEvent event) =>
        hasBar && event.localPosition.dy < WindowBar.height;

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
            ..onTapUp = tap,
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
}

class _BarTap extends TapGestureRecognizer {
  late bool Function(PointerEvent event) startsIn;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      startsIn(event) && super.isPointerAllowed(event);
}
