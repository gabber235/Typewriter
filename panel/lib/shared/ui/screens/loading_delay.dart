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
/// screen, the inner one shows it at once and [waited] goes on, so the user
/// sees one screen and not two.
class LoadingDelay extends HookWidget {
  const LoadingDelay({required this.waiting, required this.builder, super.key});

  final bool waiting;

  /// Builds the content; `showScreen` is true while the loading screen is due.
  final Widget Function(BuildContext context, {required bool showScreen})
  builder;

  /// How long the screen of this wait stood already when [context] came into
  /// it, which is only so when it goes on with another one.
  static Duration waited(BuildContext context) =>
      switch (_LoadingScreenShown.since(context)) {
        final since? => clock.now().difference(since),
        null => Duration.zero,
      };

  @override
  Widget build(BuildContext context) {
    final wait = useMemoized(Object.new, [waiting]);
    final before = useMemoized(() => _LoadingScreenShown.since(context));
    final dueWait = useState<Object?>(waiting && before != null ? wait : null);
    final since = useRef(before);
    useEffect(() {
      if (!waiting || dueWait.value == wait) return null;
      return Timer(loadingScreenDelay, () {
        since.value = clock.now();
        dueWait.value = wait;
      }).cancel;
    }, [wait]);
    return _LoadingScreenShown(
      since: dueWait.value == null ? null : since.value,
      child: Builder(
        builder: (context) =>
            builder(context, showScreen: waiting && dueWait.value == wait),
      ),
    );
  }
}

/// Tells a wait that starts below since when the wait above it shows its
/// loading screen, or null when it never got that far.
class _LoadingScreenShown extends InheritedWidget {
  const _LoadingScreenShown({required this._since, required super.child});

  final DateTime? _since;

  /// Read once when a wait mounts, so it registers no dependency.
  static DateTime? since(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_LoadingScreenShown>()?._since;

  @override
  bool updateShouldNotify(_LoadingScreenShown oldWidget) => false;
}
