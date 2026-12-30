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

/// The list of players, which follows who is online while it is open.
///
/// Nobody in it ever moves: who joins comes last, and who leaves keeps their
/// row. On a busy server the wrong player would otherwise slip under the pointer
/// just before the click.
class _PlayerMenu extends HookConsumerWidget {
  const _PlayerMenu({required this.scope, required this.close});

  final AuthoringScope scope;
  final VoidCallback close;

  /// The most players it offers again.
  static const _again = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final target = ref.watch(chosenTargetProvider(scope));
    void choose(OnlinePlayer? player) {
      ref.read(chosenPlayerProvider(scope).notifier).choose(player);
      close();
    }

    final online = ref.watch(onlinePlayersProvider(scope));
    final listed = useRef(const <OnlinePlayer>[]);
    if (online.value case final now?) {
      listed.value = _inPlace(listed.value, now);
    }
    final players = online.hasValue ? listed.value : const <OnlinePlayer>[];
    final here = {...?online.value?.map((player) => player.session)};
    final connections = players.groupListsBy(
      (player) => player.session.protagonist,
    );

    // A list a person takes in at a glance needs no shortcut to a part of it.
    final before = useMemoized(() {
      if (players.length <= ChoiceMenu.glance) return const <RecentPlayer>[];
      final recent = [
        if (target != null)
          RecentPlayer(player: target.session.protagonist, name: target.name),
        ...ref
            .read(recentPlayersProvider(scope))
            .where((recent) => recent.player != target?.session.protagonist),
      ];
      final (away, there) = (
        recent.whereNot((it) => connections.containsKey(it.player)),
        recent.where((it) => connections.containsKey(it.player)),
      );
      return [...there, ...away].take(_again).toList();
    }, [online.hasValue]);
    final again = {for (final recent in before) recent.player};

    ChoiceMenuEntry row(OnlinePlayer player) {
      final left = !here.contains(player.session);
      return ChoiceMenuEntry(
        label: player.name,
        icon: PlayerHead(name: player.name, size: 18),
        // Tells two connections of one player apart.
        detail: !left && connections[player.session.protagonist]!.length > 1
            ? Text("On ${player.engine}")
            : null,
        enabled: !left,
        note: left ? "Left" : null,
        checked: player.session == target?.session,
        onSelected: () => choose(player),
      );
    }

    final nobody = ChoiceMenuSection(
      entries: [
        if (chosen != null)
          ChoiceMenuEntry(
            label: "Choose nobody",
            icon: const Icon(Icons.person_off),
            onSelected: () => choose(null),
          ),
      ],
    );
    final others = [
      for (final player in players)
        if (!again.contains(player.session.protagonist)) row(player),
    ];

    return ChoiceMenu(
      // Whether there is a search shows once it is known who is online.
      key: ValueKey(online.hasValue),
      searchHint: players.length > ChoiceMenu.glance
          ? "Search ${here.length} online players"
          : "Search online players",
      emptyMessage: switch (online) {
        AsyncValue(:final error?) => "$error",
        AsyncValue(hasValue: false) => "Looking who is online",
        _ => "Nobody is online",
      },
      sections: before.isEmpty
          ? [ChoiceMenuSection(entries: others), nobody]
          : [
              ChoiceMenuSection(
                title: "Recent",
                entries: [
                  for (final recent in before)
                    if (connections[recent.player] case final there?)
                      ...there.map(row)
                    else
                      ChoiceMenuEntry(
                        label: recent.name,
                        icon: PlayerHead(name: recent.name, size: 18),
                        enabled: false,
                        note: "Offline",
                        onSelected: () {},
                      ),
                ],
              ),
              nobody,
              ChoiceMenuSection(title: "Others online", entries: others),
            ],
    );
  }

  /// The players of [now] in the places they had in [before], with those who
  /// joined after them. Who went to another server keeps their place too.
  static List<OnlinePlayer> _inPlace(
    List<OnlinePlayer> before,
    List<OnlinePlayer> now,
  ) {
    final left = {for (final player in now) player.session: player};
    final same = [for (final player in before) left.remove(player.session)];
    return [
      for (final (index, player) in before.indexed)
        same[index] ??
            left.remove(
              left.keys.firstWhereOrNull(
                (session) => session.protagonist == player.session.protagonist,
              ),
            ) ??
            player,
      ...left.values,
    ];
  }
}
