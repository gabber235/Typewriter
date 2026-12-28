part of "sidebar.dart";

/// Names a group of lines in the sidebar.
class SidebarHeader extends StatelessWidget {
  const SidebarHeader({required this.text, super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Rises(
    child: Padding(
      padding: EdgeInsetsDirectional.only(
        top: context.spacing.space6,
        bottom: context.spacing.space1,
        start: context.spacing.space3,
        end: context.spacing.space3,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: context.colors.contentSecondary.withValues(alpha: 0.72),
          ),
        ),
      ),
    ),
  );
}

/// Navigates to an internal route and reflects the active route selection.
///
/// The route controller is read from the nearest [StackRouterScope]. If no
/// controller is available, the link remains visible but cannot be activated.
class SidebarLink extends ConsumerWidget {
  const SidebarLink({
    required this.icon,
    required this.text,
    required this.route,
    this.trailing,
    super.key,
  });
  final Widget icon;
  final String text;
  final PageRouteInfo route;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(currentRouteProvider);
    final router = StackRouterScope.of(context, watch: true)?.controller;
    final selected =
        router?.isRouteActive(route.flattened.last.routeName) ?? false;
    return NavigationRow(
      icon: icon,
      label: text,
      selected: selected,
      trailing: trailing,
      onPressed: router == null
          ? null
          : () {
              if (!selected) router.navigate(route);
            },
    );
  }
}

/// Support community destination opened by the help menu.
const discordUrl = "https://discord.gg/j5WWscvQkW";

/// Typewriter documentation destination opened by the help menu.
const docsUrl = "https://docs.typewritermc.com";

/// The end of the sidebar: who is signed in, and where to find help.
class SidebarFooter extends StatelessWidget {
  const SidebarFooter({super.key});

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space1,
    children: const [
      Expanded(child: UserMenu()),
      HelpMenu(),
    ],
  );
}

/// Everything that helps a person who is stuck.
class HelpMenu extends HookConsumerWidget {
  const HelpMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useMenuController();
    return ContextMenuRegion(
      enableGestures: false,
      controller: controller,
      items: [
        MenuItem(
          label: "Documentation",
          icon: const Icones(MaterialSymbols.book),
          onPressed: () => Uri.parse(docsUrl).launchExternally(),
        ),
        MenuItem(
          label: "Support",
          icon: const Icones(MaterialSymbols.contact_support_rounded),
          onPressed: () => Uri.parse(discordUrl).launchExternally(),
        ),
        MenuItem(
          label: "Keyboard shortcuts",
          icon: const Icon(Icons.keyboard_outlined),
          command: GeneralCommands.showShortcuts,
          onPressed: () => showKeyboardShortcuts(context),
        ),
        MenuItem(
          label: "Copy support details",
          icon: const Icones(MaterialSymbols.content_copy),
          onPressed: () => _copySupportDetails(context, ref),
        ),
      ],
      builder: (context, controller, _) => Button.icon(
        label: "Help",
        icon: const Icon(Icons.help_outline_rounded),
        selected: controller.isOpen,
        onPressed: ContextMenuRegion.onPress(controller),
      ),
    );
  }

  /// Copies what a supporter needs to find this user's problem in the logs.
  /// It holds identifiers only, no name, email or token.
  Future<void> _copySupportDetails(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authSessionProvider).value?.user;
    final details = [
      "Panel: ${AppConfig.version}",
      "Platform: ${kIsWeb ? "web on " : ""}${defaultTargetPlatform.name}",
      if (user != null) "User: ${user.sub}",
      if (ref.read(organizationIdProvider) case final organization?)
        "Organization: ${organization.id}",
      if (ref.read(realmIdProvider) case final realm?) "Realm: ${realm.id}",
      "Time: ${clock.now().toUtc().toIso8601String()}",
    ];
    try {
      await Clipboard.setData(ClipboardData(text: details.join("\n")));
      if (!context.mounted) return;
      Notices.of(context).done("Support details copied");
    } on Object catch (_) {
      if (!context.mounted) return;
      Notices.of(context).problem("Could not copy the support details.");
    }
  }
}
