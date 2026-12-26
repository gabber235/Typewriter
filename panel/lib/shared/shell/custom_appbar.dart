import "package:typewriter_panel/typewriter_panel.dart";

/// Opens the route supplied navigation surface with its provider scope intact.
class SidebarMenuButton extends StatelessWidget {
  const SidebarMenuButton({
    required this.sidebar,
    this.tooltip = "Open navigation",
    this.icon = const Icon(Icons.menu),
    super.key,
  });

  final Widget sidebar;
  final String tooltip;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: icon,
      onPressed: () => showPanelSheet<void>(
        context: context,
        builder: (context) => Padding(
          padding: EdgeInsets.symmetric(horizontal: context.spacing.space4),
          child: sidebar,
        ),
      ),
    );
  }
}

/// Composes workspace selectors with shared spacing and horizontal scrolling.
///
/// Route selection and selector popup ownership remain with each child.
class AppBarBreadcrumbs extends StatelessWidget {
  const AppBarBreadcrumbs({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space2,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0)
            Icones(
              MaterialSymbols.chevron_right,
              size: 16,
              color: context.colors.contentSecondary,
            ),
          children[index],
        ],
      ],
    ),
  );
}
