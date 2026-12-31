import "package:typewriter_panel/typewriter_panel.dart";

/// Goes from one page to the next the way the router does, in a route that
/// stays the same while it shows something else, such as another resource.
///
/// [page] is what [child] shows. Another one arrives, see [PageArrival], and the
/// same one only updates. Each page has a state of its own, and one that leaves
/// can no longer be used. The keyboard goes along when it was on the page.
class PageSwitch extends StatefulWidget {
  const PageSwitch({
    required this.page,
    required this.child,
    this.covers = false,
    super.key,
  });

  final Object page;
  final Widget child;

  /// Whether a page that arrives covers the one before, which stays below it
  /// until then. Between two dark pages on a light ground nothing flashes that
  /// way. The pages have to be opaque for it.
  final bool covers;

  /// Whether [context] is on a page that leaves. The same page may be there
  /// twice then, when somebody went away and right back.
  static bool leaves(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Leaves>()?.leaves ?? false;

  @override
  State<PageSwitch> createState() => _PageSwitchState();
}

class _PageSwitchState extends State<PageSwitch> with TickerProviderStateMixin {
  /// The page to show, and below it those that still leave.
  late final List<_Page> _pages = [_page()..arriving.value = 1];

  _Page _page() => _Page(
    id: widget.page,
    child: widget.child,
    arriving: AnimationController(
      vsync: SteadyTickers(this),
      duration: PageArrival.takes,
    ),
  );

  @override
  void didUpdateWidget(PageSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = _pages.last;
    if (before.id == widget.page) {
      before.child = widget.child;
      return;
    }
    final hadFocus = before.focus.hasFocus;
    final next = _page();
    before
      ..leaving = widget.covers ? kAlwaysDismissedAnimation : next.arriving
      ..size = (context.findRenderObject()! as RenderBox).size;
    _pages.add(next);
    unawaited(next.arriving.forward().then((_) => _dropBefore(next)));
    if (!hadFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.last == next) next.takeFocusFrom(before);
    });
  }

  void _dropBefore(_Page page) {
    if (!mounted) return;
    final gone = _pages.sublist(0, _pages.indexOf(page));
    setState(() => _pages.removeRange(0, gone.length));
    // They still listen until this frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final page in gone) {
        page.dispose();
      }
    });
  }

  @override
  void dispose() {
    for (final page in _pages) {
      page.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (final page in _pages)
        ExcludeInteraction(
          key: ObjectKey(page),
          excluding: page != _pages.last,
          child: PageArrival(
            arriving: page.arriving,
            leaving: page.leaving,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: page.size?.width,
              maxWidth: page.size?.width,
              minHeight: page.size?.height,
              maxHeight: page.size?.height,
              child: _Leaves(
                leaves: page != _pages.last,
                child: Focus(focusNode: page.focus, child: page.child),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Leaves extends InheritedWidget {
  const _Leaves({required this.leaves, required super.child});

  final bool leaves;

  @override
  bool updateShouldNotify(_Leaves oldWidget) => leaves != oldWidget.leaves;
}

class _Page {
  _Page({required this.id, required this.child, required this.arriving});

  final Object id;
  Widget child;
  final AnimationController arriving;

  /// The arrival of the next page.
  Animation<double> leaving = kAlwaysDismissedAnimation;

  /// The size it had when it began to leave. It keeps that, so nothing on it
  /// moves when the next page gets more or less room.
  Size? size;

  final focus = FocusNode(
    debugLabel: "PageSwitch page",
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Takes the keyboard over, unless something else has it by now.
  void takeFocusFrom(_Page before) {
    final lost =
        before.focus.hasFocus ||
        FocusManager.instance.primaryFocus is FocusScopeNode?;
    if (!lost) return;
    final place =
        focus.descendants.whereType<FocusScopeNode>().firstOrNull ??
        focus.traversalDescendants.firstOrNull;
    place?.requestFocus();
  }

  void dispose() {
    arriving.dispose();
    focus.dispose();
  }
}
