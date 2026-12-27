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
      choices: players,
      name: "players",
      controller: ref.watch(playerSelectorPopupProvider(scope)),
      face: (_) => SelectorFace(
        label: label,
        empty: online == null,
        icon: Icon(
          Icons.person,
          color: online == null ? null : context.colors.online,
        ),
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
class _PlayerMenu extends ConsumerWidget {
  const _PlayerMenu({required this.scope, required this.onSelect});

  final AuthoringScope scope;
  final void Function(OnlinePlayer?) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final target = ref.watch(chosenTargetProvider(scope));
    void choose(OnlinePlayer? player) {
      ref.read(chosenPlayerProvider(scope).notifier).choose(player);
      onSelect(player);
    }

    final players = ref.watch(onlinePlayersProvider(scope)).value ?? const [];
    final connections = players.groupListsBy(
      (player) => player.session.protagonist,
    );

    return ChoiceMenu(
      searchHint: "Search online players",
      emptyMessage: "Nobody is online",
      sections: [
        ChoiceMenuSection(
          entries: [
            for (final player in players)
              ChoiceMenuEntry(
                label: player.name,
                icon: Icon(Icons.person, color: context.colors.online),
                // Tells two connections of one player apart.
                detail: connections[player.session.protagonist]!.length > 1
                    ? Text("On ${player.engine}")
                    : null,
                checked: player.session == target?.session,
                onSelected: () => choose(player),
              ),
          ],
        ),
        if (chosen != null)
          ChoiceMenuSection(
            entries: [
              ChoiceMenuEntry(
                label: "Choose nobody",
                icon: const Icon(Icons.person_off),
                onSelected: () => choose(null),
              ),
            ],
          ),
      ],
    );
  }
}
