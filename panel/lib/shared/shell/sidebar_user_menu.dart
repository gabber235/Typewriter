part of "sidebar.dart";

/// Provides the signed in user's account, appearance, support, and sign out menu.
///
/// Sign out failures stay at the menu boundary and become a single user visible
/// error. Account identity and avatar data come from [authSessionProvider],
/// while appearance changes are written through [appearanceProvider].
class UserMenu extends HookConsumerWidget {
  const UserMenu({this.compact = false, super.key});

  /// Shows only the picture, where the name has no room.
  final bool compact;

  List<MenuItem> _buildMenuItems(
    BuildContext context,
    WidgetRef ref,
    ThemeMode currentThemeMode,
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

        final items = _buildMenuItems(context, ref, currentThemeMode);

        final picture = CircleAvatar(
          radius: compact ? 14 : 12,
          foregroundImage: NetworkImage(avatarUrl),
          // Shows until the picture loads, or when it cannot.
          child: ExcludeSemantics(
            child: Text(
              name.characters.take(1).toUpperCase().toString(),
              style: Theme.of(context).textTheme.labelMedium,
              textScaler: TextScaler.noScaling,
            ),
          ),
        );
        final menu = ContextMenuRegion(
          // The compact button shows no name, so its menu does.
          items: compact
              ? [MenuItem.section(label: name, items: items)]
              : items,
          enableGestures: false,
          matchWidth: !compact,
          controller: controller,
          builder: (context, controller, _) => Pressable(
            label: name,
            // The compact button is a circle around the picture.
            radius: compact ? 999 : context.shapes.medium,
            fill: controller.isOpen ? GlidingSelection.colorOf(context) : null,
            onPressed: ContextMenuRegion.onPress(controller),
            child: compact
                ? Padding(
                    padding: EdgeInsets.all(context.spacing.space2),
                    child: picture,
                  )
                : NavigationRowFace(icon: picture, label: name),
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
