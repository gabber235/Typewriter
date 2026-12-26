import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What the controls of one editor ask the game servers of a Realm: events
/// about the player its user chose, and values for saved fields.
final class EngineActions {
  /// Rebuilds the widget of [ref] when the user chooses another player.
  EngineActions.watch(this._context, this._ref, this.scope)
    : events = _ref.watch(engineEventsProvider(scope)),
      target = _ref.watch(chosenTargetProvider(scope)),
      _userId = _ref.watch(userIdProvider).value;

  final BuildContext _context;
  final WidgetRef _ref;
  final AuthoringScope scope;
  final EngineEvents events;
  final OnlinePlayer? target;
  final String? _userId;

  skir.EventTarget get destination => switch (target) {
    final player? => skir.EventTarget.wrapSelected(player.session),
    null => skir.EventTarget.single,
  };

  HostContext hostContext({skir.ResourceId? activeResource}) => HostContext(
    activeResource: activeResource,
    session: switch (_userId) {
      final userId? => skir.Session(
        protagonist: skir.PrincipalId(kind: "user", id: userId),
        id: skir.SessionId(value: tabSessionId()),
      ),
      null => null,
    },
    targetProtagonist: target?.session.protagonist,
    targetName: target?.name,
  );

  Stream<ActionAvailability> availabilityOf(skir.DataValue event) =>
      events.watch(event, target: destination);

  Future<PortablePresentationWriteResult> emit(skir.DataValue event) async {
    final result = await events.send(event, target: destination);
    return result.toWriteResult(selected: target);
  }

  /// Fills one field and offers to take that back. Both outlive the editor.
  Future<PortablePresentationWriteResult> fill(
    skir.DataValue event,
    skir.ValueLocation into,
  ) async {
    final container = ProviderScope.containerOf(_context, listen: false);
    final snackBars = SnackBars.of(_context);
    final result = await _ref
        .read(fieldFillsProvider(scope))
        .fill(event, into: into, target: destination, selected: target);
    switch (result) {
      case FieldNotFilled(:final message):
        if (!_context.mounted) snackBars.showError(message);
        return PortablePresentationWriteResult.rejected([
          PortablePresentationDiagnostic(
            code: "field_not_filled",
            message: message,
            severity: skir.DiagnosticSeverity.error,
          ),
        ]);
      case FieldFilled(:final place):
        Future<void> undo() async {
          try {
            final refused = await container
                .read(fieldFillsProvider(scope))
                .undo(result);
            if (refused != null) snackBars.showError(refused);
          } on SubmissionException catch (error) {
            snackBars.showError(error.toString());
          }
        }
        snackBars.showUndoable("Filled $place", undo: () => unawaited(undo()));
        return const PortablePresentationWriteResult.applied();
    }
  }
}
