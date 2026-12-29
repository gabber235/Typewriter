import "package:typewriter_panel/typewriter_panel.dart";

/// A main control with less used actions beside it, which show once the user
/// turns to it.
///
/// The actions always keep their space, so nothing moves when they show. Where
/// both do not fit side by side, they stand below the main control.
class RevealedActions extends StatelessWidget {
  const RevealedActions({
    required this.actions,
    required this.child,
    super.key,
  });

  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => RevealScope(
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: context.spacing.space1,
      runSpacing: context.spacing.space1,
      children: [
        child,
        Revealed(
          child: Row(mainAxisSize: MainAxisSize.min, children: actions),
        ),
      ],
    ),
  );
}

/// Shows everything [Revealed] in [child] once the user turns to it: by hovering
/// it, by moving focus into it, or by touching it. Without a mouse, or with a
/// screen reader, it always shows.
class RevealScope extends HookWidget {
  const RevealScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mouse = RendererBinding.instance.mouseTracker;
    useListenable(mouse);
    final hovered = useState(false);
    final focused = useState(false);
    final touched = useState(false);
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
          child: _Reveals(
            shown:
                hovered.value ||
                focused.value ||
                touched.value ||
                !mouse.mouseIsConnected ||
                MediaQuery.accessibleNavigationOf(context),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// What a [RevealScope] shows only when it matters. The keyboard reaches it
/// while it is hidden.
class Revealed extends StatelessWidget {
  const Revealed({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown =
        context.dependOnInheritedWidgetOfExactType<_Reveals>()?.shown ?? true;
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: 150.ms,
        alwaysIncludeSemantics: true,
        child: child,
      ),
    );
  }
}

class _Reveals extends InheritedWidget {
  const _Reveals({required this.shown, required super.child});

  final bool shown;

  @override
  bool updateShouldNotify(_Reveals old) => shown != old.shown;
}
