part of "sidebar.dart";

/// Provides the signed in user's account, appearance, support, and sign out menu.
///
/// Sign out failures stay at the menu boundary and become a single user visible
/// error. Account identity and avatar data come from [authSessionProvider],
/// while appearance changes are written through [appearanceProvider].
class UserMenu extends HookConsumerWidget {
  const UserMenu({
    this.compact = false,
    this.expand = true,
    this.showLinks = true,
    super.key,
  });

  final bool compact;
  final bool expand;

  /// Whether the menu holds Support and Documentation. Leave them out where
  /// the sidebar shows those links itself.
  final bool showLinks;

  List<MenuItem> _buildMenuItems(
    BuildContext context,
    WidgetRef ref,
    ThemeMode currentThemeMode,
    UserInfo user,
  ) {
    MenuItem theme(ThemeMode mode, String label, String icon) => MenuItem(
      label: label,
      icon: Icones(icon),
      checked: mode == currentThemeMode,
      onPressed: () => ref.read(appearanceProvider.notifier).mode(mode),
    );

    return [
      MenuItem.submenu(
        label: "Appearance",
        icon: Icones(MaterialSymbols.palette),
        items: [
          theme(ThemeMode.system, "System", MaterialSymbols.brightness_auto),
          theme(ThemeMode.light, "Light", MaterialSymbols.light_mode),
          theme(ThemeMode.dark, "Dark", MaterialSymbols.dark_mode),
        ],
      ),
      const MenuItem.divider(),
      if (showLinks) ...[
        MenuItem(
          label: "Support",
          icon: Icones(MaterialSymbols.contact_support_rounded),
          onPressed: () => Uri.parse(discordUrl).launchExternally(),
        ),
        MenuItem(
          label: "Documentation",
          icon: Icones(MaterialSymbols.book),
          onPressed: () => Uri.parse(docsUrl).launchExternally(),
        ),
      ],
      MenuItem(
        label: "Keyboard shortcuts",
        icon: const Icon(Icons.keyboard_outlined),
        command: GeneralCommands.showShortcuts,
        onPressed: () => showKeyboardShortcuts(context),
      ),
      MenuItem(
        label: "Copy support details",
        icon: Icones(MaterialSymbols.content_copy),
        onPressed: () => _copySupportDetails(context, ref, user),
      ),
      const MenuItem.divider(),
      MenuItem(
        label: "Sign out",
        icon: Icones(MaterialSymbols.logout),
        color: context.colors.contentDanger,
        hold: const ButtonHold.light("You have to sign in again."),
        onPressed: () async {
          try {
            await ref.signOutVoluntarily(context);
          } on Object catch (_) {
            if (!context.mounted) return;
            Notices.of(context)
                .problem("Could not sign out. Please try again.");
          }
        },
      ),
    ];
  }

  /// Copies what a supporter needs to find this user's problem in the logs.
  /// It holds identifiers only, no name, email or token.
  Future<void> _copySupportDetails(
    BuildContext context,
    WidgetRef ref,
    UserInfo user,
  ) async {
    final details = [
      "Panel: ${AppConfig.version}",
      "Platform: ${kIsWeb ? "web on " : ""}${defaultTargetPlatform.name}",
      "User: ${user.sub}",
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The session is loaded before the shell shows, so the menu never passes
    // through a loading state taller than the compact app bar.
    final userInfoAsync = ref
        .watch(authSessionProvider)
        .whenData(
          (session) =>
              session?.user ?? (throw Exception("User not authenticated")),
        );
    final currentThemeMode = ref.watch(appearanceProvider);

    final controller = useMenuController();

    return userInfoAsync(
      name: "user info",
      loading: const Shimmer(
        label: "user info",
        child: Bone(radius: 14, child: SizedBox.square(dimension: 28)),
      ),
      // Nobody is signed in for a moment while the panel signs out.
      error: (_, _) => const SizedBox.shrink(),
      builder: (user) {
        final name = user.name ?? user.username ?? user.sub;
        final avatarUrl = user.avatarUrl ?? "$userIconUrl&seed=${user.sub}";

        final text = Text(
          name,
          style: Theme.of(context).textTheme.bodyMedium,
          overflow: TextOverflow.ellipsis,
        );

        final items = _buildMenuItems(context, ref, currentThemeMode, user);

        // The compact button is a circle around the picture. Elsewhere the
        // button fills its row.
        final radius = compact
            ? BorderRadius.circular(999)
            : context.shapes.mediumBorderRadius;

        final menu = ContextMenuRegion(
          // The compact button shows no name, so its menu does.
          items: compact
              ? [MenuItem.section(label: name, items: items)]
              : items,
          enableGestures: false,
          matchWidth: !compact,
          controller: controller,
          builder: (context, controller, _) => Material(
            color: controller.isOpen
                ? Theme.of(context).hoverColor
                : Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              onTap: ContextMenuRegion.onPress(controller),
              borderRadius: radius,
              child: Padding(
                padding: EdgeInsets.all(
                  compact ? context.spacing.space2 : context.spacing.space3,
                ),
                child: Row(
                  mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    CircleAvatar(
                      radius: 14,
                      foregroundImage: NetworkImage(avatarUrl),
                      // Shows until the picture loads, or when it cannot.
                      child: ExcludeSemantics(
                        child: Text(
                          name.characters.take(1).toUpperCase().toString(),
                          style: Theme.of(context).textTheme.labelMedium,
                          textScaler: TextScaler.noScaling,
                        ),
                      ),
                    ),
                    if (!compact) ...[
                      SizedBox(width: context.spacing.space3),
                      if (expand) Expanded(child: text) else text,
                      SizedBox(width: context.spacing.space2),
                      Icones(
                        MaterialSymbols.unfold_more,
                        size: 18,
                        color: context.colors.contentSecondary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
        // A wider slot must not stretch the circle.
        return compact
            ? Center(widthFactor: 1, heightFactor: 1, child: menu)
            : menu;
      },
    );
  }
}
