import "package:typewriter_panel/typewriter_panel.dart";

part "player_selector.g.dart";

@riverpod
AnchoredPopupController playerSelectorPopup(Ref ref, AuthoringScope scope) {
  final controller = AnchoredPopupController();
  ref.onDispose(() {
    controller
      ..close(reason: PopupCloseReason.scopeChanged)
      ..dispose();
  });
  return controller;
}

/// Lets the user choose the player that actions of the editor are for. The
/// choice asks nothing of that player.
class PlayerSelector extends ConsumerWidget {
  const PlayerSelector({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final online = ref.watch(chosenTargetProvider(scope));
    final players = ref.watch(onlinePlayersProvider(scope));
    final label = online?.name ?? _missing(chosen, players.value ?? const []);
    return SelectorPopup<OnlinePlayer?>(
      asyncValue: players,
      name: "players",
      controller: ref.watch(playerSelectorPopupProvider(scope)),
      buttonBuilder: (_) => LayoutBuilder(
        builder: (context, constraints) {
          final icon = Icon(
            Icons.person,
            size: 16,
            color: online == null
                ? context.colors.contentDisabled
                : context.colors.online,
          );
          if (constraints.maxWidth <= constraints.maxHeight) {
            return Tooltip(message: label, child: icon);
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              SizedBox(width: context.spacing.space2),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          );
        },
      ),
      contentBuilder: (players, _, onSelect) =>
          _PlayerMenu(scope: scope, onSelect: onSelect),
    );
  }

  /// Why actions have no player now.
  static String _missing(PlayerChoice? chosen, List<OnlinePlayer> players) {
    if (chosen == null) return "Choose player";
    final connections = players.where(
      (player) => player.session.protagonist == chosen.player,
    );
    if (connections.length > 1) return "Choose a connection";
    final name = chosen.name;
    return name == null ? "Chosen player is offline" : "$name left";
  }
}

/// Follows who is online while the menu is open.
class _PlayerMenu extends HookConsumerWidget {
  const _PlayerMenu({required this.scope, required this.onSelect});

  final AuthoringScope scope;
  final void Function(OnlinePlayer?) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useState("");
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final target = ref.watch(chosenTargetProvider(scope));
    void choose(OnlinePlayer? player) {
      ref.read(chosenPlayerProvider(scope).notifier).choose(player);
      onSelect(player);
    }

    final players = ref.watch(onlinePlayersProvider(scope)).value ?? const [];
    final shown = players
        .where(
          (player) =>
              player.name.toLowerCase().contains(query.value.toLowerCase()),
        )
        .toList();
    final connections = players.groupListsBy(
      (player) => player.session.protagonist,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectorSearchField(searchQuery: query, hintText: "Search players"),
        const SelectorSectionHeader(title: "Online players"),
        if (shown.isEmpty)
          Padding(
            padding: EdgeInsets.all(context.spacing.space4),
            child: Text(
              players.isEmpty
                  ? "Nobody is online"
                  : "No online player has this name",
            ),
          ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final player = shown[index];
              final several =
                  connections[player.session.protagonist]!.length > 1;
              return ListTile(
                dense: true,
                selected: player.session == target?.session,
                leading: const Icon(Icons.person, size: 20),
                title: Text(player.name),
                // Tells two connections of one player apart.
                subtitle: several ? Text("On ${player.engine}") : null,
                trailing: player.session == target?.session
                    ? const Icon(Icons.check, size: 16)
                    : null,
                onTap: () => choose(player),
              );
            },
          ),
        ),
        if (chosen != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.person_off, size: 20),
            title: const Text("Choose nobody"),
            onTap: () => choose(null),
          ),
        SizedBox(height: context.spacing.space2),
      ],
    );
  }
}
