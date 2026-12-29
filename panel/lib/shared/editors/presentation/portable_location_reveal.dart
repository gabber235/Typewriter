import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Coordinates the latest navigation request with controls that may mount later.
/// Requests stay pending until a matching ancestor location registers. The most
/// specific mounted target wins, optionally restricted to a presentation role.
/// One that only surrounds the location and has no control yet does not count:
/// that is a card of the resource, or a page whose fields still come. Neither
/// does one on a page that another page covers or takes the place of.
/// The caller owns disposal and can invalidate a request through isCurrent.
class PortableLocationRevealController {
  final Map<Object, _LocationTarget> _targets = {};
  skir.ValueLocation? _pending;
  skir.PresentationRole? _pendingPresentation;
  bool Function()? _pendingIsCurrent;
  bool _pendingTyping = false;
  bool _scheduled = false;
  bool _closed = false;

  /// With [typing] a text field there is ready to type in at once.
  void request(
    skir.ValueLocation location, {
    skir.PresentationRole? presentation,
    bool typing = false,
    bool Function()? isCurrent,
  }) {
    if (_closed) return;
    _pending = location;
    _pendingPresentation = presentation;
    _pendingIsCurrent = isCurrent;
    _pendingTyping = typing;
    _schedule();
  }

  void _register(
    Object id,
    skir.ValueLocation location,
    _Reveal Function() reveal,
    bool Function() isCovered,
    skir.PresentationRole? presentation,
  ) {
    if (_closed) return;
    _targets[id] = _LocationTarget(location, reveal, isCovered, presentation);
    _schedule();
  }

  void _schedule() {
    if (_scheduled || _closed || _pending == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_closed) return;
      final pending = _pending;
      if (pending == null) return;
      if (!(_pendingIsCurrent?.call() ?? true)) {
        _pending = null;
        _pendingIsCurrent = null;
        return;
      }
      final candidates =
          _targets.values
              .where(
                (target) =>
                    target.location.resource == pending.resource &&
                    (_pendingPresentation == null ||
                        target.presentation == _pendingPresentation) &&
                    pending.path.isAtOrBelow(target.location.path) &&
                    !target.isCovered(),
              )
              .toList()
            ..sort(
              (a, b) => b.location.path.segments.length.compareTo(
                a.location.path.segments.length,
              ),
            );
      if (candidates.isEmpty) return;
      final target = candidates.first;
      switch (target.reveal()) {
        case _Reveal.opening:
          _schedule();
          return;
        case _Reveal.shown when target.location.path != pending.path:
          return;
        case _Reveal.shown || _Reveal.focused:
          break;
      }
      if (_pendingTyping) _beginTyping();
      _pending = null;
      _pendingPresentation = null;
      _pendingIsCurrent = null;
    });
  }

  void _beginTyping() {
    FocusManager.instance.applyFocusChangesIfNeeded();
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return;
    Actions.maybeInvoke(focused, const BeginTypingIntent());
  }

  void dispose() {
    _closed = true;
    _pending = null;
    _pendingPresentation = null;
    _pendingIsCurrent = null;
    _targets.clear();
  }
}

/// What came of bringing a location into view.
enum _Reveal {
  /// Something there has the keyboard now.
  focused,

  /// It is in view, and nothing there takes the keyboard.
  shown,

  /// Something folded around it opens first.
  opening,
}

/// Something that folds, which opens when a location inside is asked for.
class RevealingFold extends InheritedWidget {
  const RevealingFold({
    required this.folded,
    required this.onOpen,
    required super.child,
    super.key,
  });

  final bool folded;
  final VoidCallback onOpen;

  /// Opens every fold around [context], and tells whether one was closed.
  static bool openAround(BuildContext context) {
    var opened = false;
    BuildContext? at = context;
    while (at != null) {
      final element = at
          .getElementForInheritedWidgetOfExactType<RevealingFold>();
      if (element == null) break;
      final fold = element.widget as RevealingFold;
      if (fold.folded) {
        fold.onOpen();
        opened = true;
      }
      BuildContext? parent;
      element.visitAncestorElements((ancestor) {
        parent = ancestor;
        return false;
      });
      at = parent;
    }
    return opened;
  }

  @override
  bool updateShouldNotify(RevealingFold oldWidget) => false;
}

final class _LocationTarget {
  const _LocationTarget(
    this.location,
    this.reveal,
    this.isCovered,
    this.presentation,
  );
  final skir.PresentationRole? presentation;
  final skir.ValueLocation location;

  /// Brings it into view.
  final _Reveal Function() reveal;

  /// Whether another page lies over the page it stands on, or that page leaves.
  final bool Function() isCovered;
}

class PortableLocationRevealScope extends InheritedWidget {
  const PortableLocationRevealScope({
    required this.controller,
    required super.child,
    this.presentation,
    super.key,
  });
  final PortableLocationRevealController controller;
  final skir.PresentationRole? presentation;
  static PortableLocationRevealScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PortableLocationRevealScope>();
  @override
  bool updateShouldNotify(PortableLocationRevealScope oldWidget) =>
      controller != oldWidget.controller ||
      presentation != oldWidget.presentation;
}

/// Registers the actual control subtree for scrolling and keyboard focus.
class PortableLocationTarget extends HookWidget {
  const PortableLocationTarget({
    required this.location,
    required this.child,
    this.onFocusChange,
    this.focusWhenEmpty = false,
    super.key,
  });
  final ValueChanged<bool>? onFocusChange;
  final skir.ValueLocation? location;
  final Widget child;

  /// Lets an inspection root receive focus when all controls are read only.
  final bool focusWhenEmpty;
  @override
  Widget build(BuildContext context) {
    final scope = PortableLocationRevealScope.maybeOf(context);
    final controller = scope?.controller;
    final route = ModalRoute.of(context);
    final identity = useMemoized(Object.new);
    final focus = useMemoized(
      () => FocusNode(
        debugLabel: "Authored location",
        skipTraversal: true,
        canRequestFocus: focusWhenEmpty,
      ),
    );
    useEffect(() => focus.dispose, [focus]);
    useEffect(() {
      if (controller == null || location == null) return null;
      controller._register(
        identity,
        location!,
        () {
          if (!context.mounted) return _Reveal.shown;
          if (RevealingFold.openAround(context)) return _Reveal.opening;
          glideToMiddle(context);
          final target = focus.traversalDescendants.firstOrNull;
          if (target != null) {
            target.requestFocus();
            return _Reveal.focused;
          }
          if (!focusWhenEmpty) return _Reveal.shown;
          focus.requestFocus();
          return _Reveal.focused;
        },
        () => !(route?.isCurrent ?? true),
        scope?.presentation,
      );
      return () => controller._targets.remove(identity);
    }, [controller, location, scope?.presentation, focusWhenEmpty, route]);
    return Focus(
      focusNode: focus,
      canRequestFocus: focusWhenEmpty,
      onFocusChange: onFocusChange,
      child: child,
    );
  }
}
