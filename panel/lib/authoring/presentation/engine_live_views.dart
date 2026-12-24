import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "engine_live_views.freezed.dart";

/// The running game of the Realm of [scope], as presentations read it.
@freezed
abstract class EngineLiveViews
    with _$EngineLiveViews
    implements PortableLiveViews {
  const factory EngineLiveViews(AuthoringScope scope) = _EngineLiveViews;

  const EngineLiveViews._();

  @override
  Widget watch(
    skir.WatchedValues values,
    Widget Function(BuildContext context, skir.WatchedState state) builder,
  ) => Consumer(
    builder: (context, ref, _) {
      // Panes that watch the same values share one view of them.
      final view = ref.watch(
        engineViewProvider(
          EngineViewRequest(
            scope: scope,
            pane: "presentation",
            values: [values],
          ),
        ),
      );
      return builder(context, view.stateOf(values.id));
    },
  );

  @override
  Widget follow(
    List<skir.TypeDefinitionId> events,
    ValueChanged<skir.DataValue> onPick,
  ) => PickFollowControl(scope: scope, events: events, onPick: onPick);
}

extension on AsyncValue<EngineViewState> {
  skir.WatchedState stateOf(String watch) {
    skir.WatchedState unavailable(String reason) =>
        skir.WatchedState.wrapUnavailable(
          skir.EventReason(code: "unavailable", message: reason),
        );
    final view = value;
    if (view == null) {
      return hasError
          ? unavailable("No game server can be reached")
          : skir.WatchedState.loading;
    }
    return switch (view.status) {
      EngineViewStatus.open => view.values[watch] ?? skir.WatchedState.loading,
      EngineViewStatus.lost => unavailable(
        view.reason ?? "The connection to the game was lost",
      ),
      EngineViewStatus.denied => unavailable(
        view.reason ?? "You may not see this",
      ),
    };
  }
}

/// Follows the chosen player from the pane this is in, and hands over what they
/// pick while it is mounted. The player has to accept it in the game first.
class PickFollowControl extends HookConsumerWidget {
  const PickFollowControl({
    required this.scope,
    required this.events,
    required this.onPick,
    super.key,
  });

  final AuthoringScope scope;

  /// The catalog types of the picks this pane reacts to.
  final List<skir.TypeDefinitionId> events;
  final ValueChanged<skir.DataValue> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // An invitation belongs to this pane and this choice of player.
    final pane = useMemoized(() => const Uuid().v4(), [
      ref.watch(chosenPlayerProvider(scope)),
    ]);
    final request = EngineViewRequest(scope: scope, pane: pane, events: events);
    final follow = ref.watch(pickFollowProvider(request));
    ref.listen(engineViewProvider(request), (before, now) {
      final pick = now.value?.pick;
      if (pick == null || pick.occurrence == before?.value?.pick?.occurrence) {
        return;
      }
      // The user may have chosen someone else since they followed this player.
      final target = ref.read(chosenTargetProvider(scope));
      if (target?.session == pick.player) onPick(pick.event);
    });
    return OutlinedButton.icon(
      onPressed: follow.act,
      icon: Icon(switch (follow.status) {
        PlayerFollowStatus.idle => Icons.add_link,
        PlayerFollowStatus.invited => Icons.hourglass_empty,
        PlayerFollowStatus.following => Icons.link,
        PlayerFollowStatus.denied => Icons.link_off,
      }, size: 18),
      label: Text(follow.label),
    );
  }
}
