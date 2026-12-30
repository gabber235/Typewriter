import "package:typewriter_panel/typewriter_panel.dart";

part "held_action.g.dart";

/// An action whose keys a person holds, or just let go of too soon.
@immutable
final class ActionHold {
  const ActionHold(this.action, this.clock, {this.slipped = false});

  final ActionShortcut action;
  final HoldClock clock;

  /// Whether the keys came up before it acted.
  final bool slipped;
}

/// The one action that is held by its keys, for the action row to show. The
/// keys work wherever the focus is, so whoever holds them looks there.
@Riverpod(keepAlive: true)
class HeldAction extends _$HeldAction {
  Timer? _forget;

  /// How long the row says to keep holding, once somebody let go too soon.
  static const _slipShows = Duration(seconds: 2);

  @override
  ActionHold? build() {
    ref.onDispose(() => _forget?.cancel());
    return null;
  }

  void begin(ActionShortcut action, HoldClock clock) {
    _forget?.cancel();
    state = ActionHold(action, clock);
  }

  /// The keys of [clock] came up before the action ran.
  void slipped(HoldClock clock) {
    final held = state;
    if (held == null || held.clock != clock) return;
    state = ActionHold(held.action, clock, slipped: true);
    _forget?.cancel();
    _forget = Timer(_slipShows, () => end(clock));
  }

  void end(HoldClock clock) {
    if (!ref.mounted || state?.clock != clock) return;
    _forget?.cancel();
    state = null;
  }
}
