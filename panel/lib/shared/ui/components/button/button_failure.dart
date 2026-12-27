import "package:typewriter_panel/typewriter_panel.dart";

/// One failed run of a button. Two runs that fail alike are two failures.
final class ButtonFault {
  ButtonFault(Object error)
    : message = error is ToldFailure ? error.message : error.toString();

  final String message;
}

/// The button whose failure is being told. A page tells one at a time.
final _telling = ValueNotifier<Object?>(null);

/// Points at [child] with a card that tells its [fault].
///
/// The card leaves by itself once a person had time to read it, and waits while
/// the pointer rests on it. A click elsewhere or the failure of another button
/// closes it, and it returns while [reached]. A click on the card itself is
/// [onDismiss], after which there is no fault left to return to.
class ButtonFailure extends HookWidget {
  const ButtonFailure({
    required this.fault,
    required this.reached,
    required this.onDismiss,
    required this.child,
    super.key,
  });

  final ButtonFault? fault;

  /// Whether a person points at [child] or has its focus.
  final bool reached;
  final VoidCallback onDismiss;
  final Widget child;

  /// Time to notice the card, and then to read each letter.
  static Duration _readingTime(String message) =>
      Duration(milliseconds: 2500 + 55 * message.length);

  @override
  Widget build(BuildContext context) {
    final portal = useMemoized(OverlayPortalController.new);
    final self = useMemoized(Object.new);
    // The card keeps its text while it leaves.
    final told = useRef("");
    // Returned on being reached, so it leaves with the pointer.
    final recalled = useRef(false);
    final arrival = useButtonCardArrival();
    final reading = useRef<Timer?>(null);
    final left = useRef(Duration.zero);
    final since = useRef(Stopwatch());

    void close() {
      if (_telling.value == self) _telling.value = null;
    }

    void read() {
      since.value
        ..reset()
        ..start();
      reading.value?.cancel();
      reading.value = Timer(left.value, close);
    }

    void pause() {
      reading.value?.cancel();
      final unread = left.value - since.value.elapsed;
      const least = Duration(seconds: 1);
      left.value = unread > least ? unread : least;
    }

    void tell(ButtonFault fault, {required bool recall}) {
      told.value = fault.message;
      recalled.value = recall;
      left.value = _readingTime(fault.message);
      // Showing a portal rebuilds the overlay, which may not happen mid build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        _telling.value = self;
        portal.show();
        arrival.forward();
        recall ? reading.value?.cancel() : read();
      });
    }

    useEffect(() {
      void follow() {
        if (_telling.value == self || !portal.isShowing) return;
        reading.value?.cancel();
        arrival.reverse().whenComplete(() {
          if (context.mounted && arrival.isDismissed) portal.hide();
        });
      }

      _telling.addListener(follow);
      return () {
        _telling.removeListener(follow);
        reading.value?.cancel();
        if (_telling.value == self) _telling.value = null;
      };
    }, const []);
    useEffect(() {
      final failed = fault;
      if (failed != null) {
        tell(failed, recall: false);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => close());
      }
      return null;
    }, [fault]);
    useEffect(() {
      final failed = fault;
      if (failed == null) return null;
      if (reached && _telling.value != self) tell(failed, recall: true);
      if (!reached && recalled.value) {
        // Leaves room to move from the button onto the card.
        left.value = const Duration(milliseconds: 400);
        read();
      }
      return null;
    }, [reached]);

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: portal,
      overlayChildBuilder: (context, layout) => ButtonCard(
        layout: layout,
        arrival: arrival,
        child: TapRegion(
          onTapOutside: (_) => close(),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => pause(),
            onExit: (_) => read(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: _FailureCard(message: told.value),
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _FailureCard extends StatelessWidget {
  const _FailureCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Shine(
        borderRadius: context.shapes.largeBorderRadius,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            context.spacing.space3,
            context.spacing.space2,
            context.spacing.space3,
            context.spacing.space2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_rounded, size: 20, color: colors.contentDanger),
              SizedBox(width: context.spacing.space2),
              Flexible(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: colors.contentPrimary),
                ),
              ),
              SizedBox(width: context.spacing.space3),
              Icon(
                Icons.close_rounded,
                size: 16,
                color: colors.contentSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
