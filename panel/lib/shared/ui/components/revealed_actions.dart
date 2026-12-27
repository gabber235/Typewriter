import "package:typewriter_panel/typewriter_panel.dart";

/// A main control with less used actions beside it, which show once the user
/// turns to it: by hovering it, by moving focus into it, or by touching it.
///
/// The actions always keep their space, so nothing moves when they show, and
/// the keyboard reaches them while they are hidden. Without a mouse, or with a
/// screen reader, they always show.
class RevealedActions extends HookWidget {
  const RevealedActions({
    required this.actions,
    required this.child,
    super.key,
  });

  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mouse = RendererBinding.instance.mouseTracker;
    useListenable(mouse);
    final hovered = useState(false);
    final focused = useState(false);
    final touched = useState(false);
    final shown =
        hovered.value ||
        focused.value ||
        touched.value ||
        !mouse.mouseIsConnected ||
        MediaQuery.accessibleNavigationOf(context);
    return TapRegion(
      onTapInside: (event) =>
          touched.value = event.kind != PointerDeviceKind.mouse,
      onTapOutside: (_) => touched.value = false,
      child: MouseRegion(
        onEnter: (_) => hovered.value = true,
        onExit: (_) => hovered.value = false,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (within) => focused.value = within,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: context.spacing.space1,
            children: [
              Flexible(child: child),
              IgnorePointer(
                ignoring: !shown,
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: 150.ms,
                  alwaysIncludeSemantics: true,
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
