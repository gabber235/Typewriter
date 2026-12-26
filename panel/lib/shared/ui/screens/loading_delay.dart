import "package:typewriter_panel/typewriter_panel.dart";

/// How long a wait stays quiet before a [LoadingScreen] covers it.
///
/// A shorter wait ends before the user could read the screen, so showing it
/// would only flash.
const loadingScreenDelay = Duration(milliseconds: 300);

/// Decides when a wait is long enough to show its [LoadingScreen].
///
/// Each time [waiting] turns true a new wait starts, and [builder] is told to
/// show the screen once that wait lasted [loadingScreenDelay]. What stands in
/// before that is up to the caller. The builder's result keeps its place in
/// the tree, so state below it survives a wait.
///
/// A wait inside another [LoadingDelay] that starts together with its
/// widget continues the outer wait: when the outer one already showed its
/// screen, the inner one shows it at once, so the user never sees a gap
/// between two screens.
class LoadingDelay extends HookWidget {
  const LoadingDelay({required this.waiting, required this.builder, super.key});

  final bool waiting;

  /// Builds the content; `showScreen` is true while the loading screen is due.
  final Widget Function(BuildContext context, {required bool showScreen})
  builder;

  @override
  Widget build(BuildContext context) {
    final wait = useMemoized(Object.new, [waiting]);
    final dueWait = useState<Object?>(
      waiting && _LoadingScreenShown.before(context) ? wait : null,
    );
    useEffect(() {
      if (!waiting || dueWait.value == wait) return null;
      return Timer(loadingScreenDelay, () => dueWait.value = wait).cancel;
    }, [wait]);
    return _LoadingScreenShown(
      shown: dueWait.value != null,
      child: Builder(
        builder: (context) =>
            builder(context, showScreen: waiting && dueWait.value == wait),
      ),
    );
  }
}

/// Tells a wait that starts below whether the wait above it reached its
/// loading screen.
class _LoadingScreenShown extends InheritedWidget {
  const _LoadingScreenShown({required this.shown, required super.child});

  final bool shown;

  /// Read once when a wait mounts, so it registers no dependency.
  static bool before(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_LoadingScreenShown>()?.shown ??
      false;

  @override
  bool updateShouldNotify(_LoadingScreenShown oldWidget) => false;
}
