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
/// choice asks nothing of that player. [builder] draws what opens the list.
class PlayerSelector extends ConsumerWidget {
  const PlayerSelector({required this.scope, required this.builder, super.key});

  final AuthoringScope scope;
  final Widget Function(BuildContext context, VoidCallback open) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final popup = ref.watch(playerSelectorPopupProvider(scope));
    Widget menu(BuildContext context, VoidCallback close) =>
        _PlayerMenu(scope: scope, close: close);
    return SheetOnPhone(
      controller: popup,
      content: menu,
      trigger: builder(context, popup.openFocused),
      popup: AnchoredPopup(
        controller: popup,
        previews: false,
        targetAnchor: Alignment.topLeft,
        popupAnchor: Alignment.bottomLeft,
        offset: const Offset(0, -6),
        // The sidebar around it at its normal width, without the margins.
        maxWidth: 232,
        popupBuilder: menu,
        builder: builder,
      ),
    );
  }
}

/// Follows who is online while the menu is open.
class _PlayerMenu extends ConsumerWidget {
  const _PlayerMenu({required this.scope, required this.close});

  final AuthoringScope scope;
  final VoidCallback close;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final target = ref.watch(chosenTargetProvider(scope));
    void choose(OnlinePlayer? player) {
      ref.read(chosenPlayerProvider(scope).notifier).choose(player);
      close();
    }

    final online = ref.watch(onlinePlayersProvider(scope));
    final players = online.value ?? const <OnlinePlayer>[];
    final connections = players.groupListsBy(
      (player) => player.session.protagonist,
    );

    return ChoiceMenu(
      searchHint: "Search online players",
      emptyMessage: switch (online) {
        AsyncValue(:final error?) => "$error",
        AsyncValue(hasValue: false) => "Looking who is online",
        _ => "Nobody is online",
      },
      sections: [
        ChoiceMenuSection(
          entries: [
            for (final player in players)
              ChoiceMenuEntry(
                label: player.name,
                icon: PlayerHead(name: player.name, size: 18),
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
