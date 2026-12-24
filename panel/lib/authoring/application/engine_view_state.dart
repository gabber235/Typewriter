import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "engine_view_state.freezed.dart";

enum EngineViewStatus {
  open,

  /// The registration ended and says nothing anymore. A new one replaces it.
  lost,

  /// This user may not have what the view asks for.
  denied,
}

/// What the panel engine told one registration of a pane.
///
/// Every tab of the user receives every change, so [apply] ignores those of
/// another view. A change that is missing in the count makes the view [lost]
/// rather than wrong.
@freezed
abstract class EngineViewState with _$EngineViewState {
  const factory EngineViewState({
    /// The id of this registration, never used for another one.
    required String view,
    required EngineViewStatus status,
    @Default("") String gateway,
    @Default(Duration(seconds: 30)) Duration lease,

    /// The newest state of each watched value, by the name of its watch.
    @Default({}) Map<String, skir.WatchedState> values,

    /// The newest record number for each inspection this tab may still read.
    @Default({}) Map<String, int> evidence,
    @Default(skir.FollowState.none) skir.FollowState follow,

    /// Who shares with this tab since before the view was opened.
    skir.Session? sharing,

    /// The last thing the followed player picked. Two equal picks differ in
    /// their occurrence.
    skir.ViewPick? pick,

    /// Why the view is lost or denied, when the engine said so.
    String? reason,
    @Default(0) int sequence,
  }) = _EngineViewState;

  const EngineViewState._();

  factory EngineViewState.opened(
    String view,
    skir.WatchViewResponse response,
  ) => switch (response) {
    skir.WatchViewResponse_openedWrapper(:final value) => EngineViewState(
      view: view,
      status: EngineViewStatus.open,
      gateway: value.gateway,
      lease: Duration(milliseconds: value.leaseMilliseconds),
      sharing: value.sharing,
    ),
    skir.WatchViewResponse_refusedErrorWrapper(
      value: skir.ViewRefusal_notPermittedWrapper(),
    ) =>
      EngineViewState(
        view: view,
        status: EngineViewStatus.denied,
        reason: "You may not see this",
      ),
    _ => EngineViewState(view: view, status: EngineViewStatus.lost),
  };

  EngineViewState apply(skir.ViewChanged changed) {
    if (changed.view != view ||
        status != EngineViewStatus.open ||
        changed.sequence <= sequence) {
      return this;
    }
    if (changed.sequence != sequence + 1) {
      return copyWith(status: EngineViewStatus.lost, evidence: const {});
    }
    final next = copyWith(sequence: changed.sequence);
    return switch (changed.change) {
      skir.ViewChanged_Change_valuesWrapper(:final value) => next.copyWith(
        values: {...values, value.watch: value.state},
      ),
      skir.ViewChanged_Change_evidenceWrapper(:final value) => next.copyWith(
        evidence: switch (value.sequence) {
          final newest? => {...evidence, value.watch: newest},
          null => {...evidence}..remove(value.watch),
        },
      ),
      skir.ViewChanged_Change_followWrapper(:final value) => next.copyWith(
        follow: value,
      ),
      skir.ViewChanged_Change_pickedWrapper(:final value) => next.copyWith(
        pick: value,
      ),
      skir.ViewChanged_Change_endedWrapper(:final value) => next.copyWith(
        evidence: const {},
        status: EngineViewStatus.lost,
        reason: value.message,
      ),
      skir.ViewChanged_Change_deniedWrapper(:final value) => next.copyWith(
        evidence: const {},
        status: EngineViewStatus.denied,
        reason: value.message,
      ),
      skir.ViewChanged_Change_unknown() => next,
    };
  }
}
