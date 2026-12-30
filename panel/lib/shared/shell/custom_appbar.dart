import "package:typewriter_panel/typewriter_panel.dart";

/// Opens the sidebar in a sheet, where the window is too narrow for one. The
/// sheet leaves once a person went somewhere.
class SidebarMenuButton extends StatelessWidget {
  const SidebarMenuButton({required this.sidebar, super.key});

  final Widget sidebar;

  @override
  Widget build(BuildContext context) => Button.icon(
    label: "Open navigation",
    icon: const Icon(Icons.menu_rounded),
    onPressed: () => showPanelSheet<void>(
      context: context,
      builder: (context) => _SidebarSheet(child: sidebar),
    ),
  );
}

class _SidebarSheet extends HookConsumerWidget {
  const _SidebarSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(navigationRouterProvider);
    useEffect(() {
      final path = router.currentPath;
      var left = false;
      void moved() {
        if (left || path == router.currentPath || !context.mounted) return;
        left = true;
        Navigator.of(context).pop();
      }

      router.addListener(moved);
      return () => router.removeListener(moved);
    }, [router]);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.space3),
        child: child,
      ),
    );
  }
}

/// Where a person is, from the widest place to the closest. Each of [places]
/// switches to another one like it.
class AppBarPlaces extends StatelessWidget {
  const AppBarPlaces({required this.places, super.key});

  final List<Widget> places;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // With too little room the closest place stays in view.
      reverse: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, place) in places.indexed) ...[
            if (index > 0)
              ExcludeSemantics(
                child: Text(
                  "/",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: context.colors.contentSecondary.withValues(
                      alpha: 0.4,
                    ),
                  ),
                ),
              ),
            // As wide as what is in view at most, so it shortens its name
            // instead of losing the side with its icon.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: place,
            ),
          ],
        ],
      ),
    ),
  );
}
