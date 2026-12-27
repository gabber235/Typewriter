import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "field_fills.freezed.dart";
part "field_fills.g.dart";

/// What became of a field a server was asked to fill.
@freezed
sealed class FieldFillResult with _$FieldFillResult {
  /// The Realm saved the value at [at] as this user's [commit]. [place] names
  /// the field for the user.
  const factory FieldFillResult.filled({
    required skir.AuthoringCommitId commit,
    required skir.ValueLocation at,
    required String place,
  }) = FieldFilled;

  /// The panel knows of no saved value. [message] tells the user why, and
  /// whether one may still appear.
  const factory FieldFillResult.notFilled(String message) = FieldNotFilled;
}

@riverpod
FieldFills fieldFills(Ref ref, AuthoringScope scope) =>
    FieldFills._(ref, scope);

/// Lets a server fill one saved field for this user.
///
/// The Realm saves the value, not this workspace, so what the user typed in
/// the field is saved first and other unsaved edits stay as they are. A fill
/// that started goes on when its editor closes.
final class FieldFills {
  FieldFills._(this._ref, this._scope);

  final Ref _ref;
  final AuthoringScope _scope;

  /// Sends [event], which names the field [into], and gives what the Realm
  /// saved. The [target] and the value the user looks at are those of this
  /// call, whatever is selected or saved while it runs. [selected] names the
  /// player in messages.
  Future<FieldFillResult> fill(
    skir.DataValue event, {
    required skir.ValueLocation into,
    required skir.EventTarget target,
    OnlinePlayer? selected,
  }) => _withEditing((editing) async {
    final seen = editing.document.valueAt(into);
    final place = into.describeIn(editing.document);
    FieldFillResult refuse(String reason) =>
        FieldFillResult.notFilled("Could not fill $place. $reason");

    if (!await _saved(editing, into)) {
      return refuse(
        "It has a change that is not saved yet. Save or discard it first",
      );
    }
    final confirmed = editing.state.confirmed;
    final window = confirmed?.window;
    if (confirmed == null || window == null) {
      return refuse("The Realm is not loaded yet");
    }
    if (confirmed.resource(into.resource) == null) {
      return refuse("Save the resource first");
    }
    if (confirmed.valueAt(into) != seen) return refuse(_changedMeanwhile);

    final ask = skir.FieldEditAsk(
      key: uuid.v4(),
      basis: skir.FieldEditBasis(
        catalog: confirmed.generation,
        window: window,
        expectations: (AuthoringEdit.fromDocument(
          confirmed,
        )..expect(into)).expectations,
      ),
      event: event,
    );
    final result = await _send(ask, target, selected, place);
    await editing.refreshConfirmed();
    return result;
  });

  /// Takes back what [filled] saved. Returns why it was not, or null once it
  /// is. Throws a [SubmissionException] when the Realm did not answer.
  Future<String?> undo(FieldFilled filled) => _withEditing((editing) async {
    if (!await _saved(editing, filled.at)) {
      return "${filled.place} has a change that is not saved yet. Save or "
          "discard it first";
    }
    return _ref
        .read(realmHistoryProvider(_scope))
        .reverse(
          filled.commit,
          step: HistoryStep.undo,
          resources: {filled.at.resource},
          editing: editing,
          work: _ref.read(localWorkControllerProvider),
        );
  });

  /// Keeps the workspace and the sender while [run] is out, also when no
  /// editor of this Realm is open any more.
  Future<T> _withEditing<T>(
    Future<T> Function(RealmEditing editing) run,
  ) async {
    final alive = _ref.keepAlive();
    final editing = _ref.listen(realmEditingProvider(_scope), (_, _) {});
    final events = _ref.listen(engineEventsProvider(_scope), (_, _) {});
    try {
      return await run(editing.read());
    } finally {
      events.close();
      editing.close();
      alive.close();
    }
  }

  /// Saves the edits of the resource at [at] that save on their own, and tells
  /// whether the Realm then holds what the user sees there. A draft the user
  /// applies stays a draft.
  Future<bool> _saved(RealmEditing editing, skir.ValueLocation at) async {
    bool same() =>
        editing.state.confirmed?.valueAt(at) == editing.document.valueAt(at);
    if (same()) return true;
    final waiting = editing.state.groups.values.where(
      (group) =>
          group.policy == EditorCommitPolicy.autosaveChanges &&
          group.resources.contains(at.resource),
    );
    for (final group in waiting.toList()) {
      if (!group.phase.blocked) await editing.workspace.save(group.id);
    }
    return same();
  }

  /// Sends [ask] once. When its answer leaves open whether a value was saved,
  /// the Realm is asked. Even "not committed" is then no reason to send it
  /// again: the first value may still be on its way, and another gateway would
  /// ask the server for a second one.
  Future<FieldFillResult> _send(
    skir.FieldEditAsk ask,
    skir.EventTarget target,
    OnlinePlayer? selected,
    String place,
  ) async {
    final result = await _ref
        .read(engineEventsProvider(_scope))
        .edit(ask, target: target);
    if (result case EngineEventEdited(
      outcome: skir.FieldEditOutcome_committedWrapper(:final value),
    )) {
      return FieldFillResult.filled(
        commit: value.commit,
        at: value.at,
        place: place,
      );
    }
    if (!result.mayHaveHappened) {
      return FieldFillResult.notFilled(
        "Could not fill $place. ${result.reason(selected)}",
      );
    }
    return switch (await _submission(ask)) {
      skir.QueryAuthoringSubmissionResponse_committedWrapper(:final value) =>
        FieldFillResult.filled(
          commit: value.id,
          at: ask.event.destination!,
          place: place,
        ),
      _ => FieldFillResult.notFilled(
        "It is not confirmed whether $place was filled. Check it before you "
        "try again",
      ),
    };
  }

  /// What the Realm knows about [ask], or null when it does not answer.
  Future<skir.QueryAuthoringSubmissionResponse?> _submission(
    skir.FieldEditAsk ask,
  ) async {
    try {
      final userId = await _ref.read(userIdProvider.future);
      if (userId == null) return null;
      return await _ref.requestSkir(
        AuthoringSubmissionQueryRouteNats(
          skir.QueryAuthoringSubmissionRequest(
            key: ask.key,
            window: ask.basis.window,
            request: sha256
                .convert(skir.FieldEditAsk.serializer.toBytes(ask))
                .toString(),
          ),
        ).operation(
          organizationId: _scope.organizationId,
          realmId: _scope.realmId,
          userId: userId,
        ),
      );
    } on NatsClientException {
      return null;
    }
  }

  static const _changedMeanwhile =
      "Someone else changed it. Check the new value and try again";
}

extension on EngineEventResult {
  bool get mayHaveHappened => switch (this) {
    EngineEventUnknown() => true,
    EngineEventEdited(:final outcome) =>
      outcome == skir.FieldEditOutcome.uncertain ||
          outcome is skir.FieldEditOutcome_unknown,
    _ => false,
  };

  String reason(OnlinePlayer? selected) =>
      switch (toWriteResult(selected: selected)) {
        PortablePresentationWriteRejected(:final diagnostics) =>
          diagnostics.map((diagnostic) => diagnostic.message).join("\n"),
        _ => "The server gave no value",
      };
}

extension on AuthoringDocument {
  skir.DataValue? valueAt(skir.ValueLocation at) => switch (read(at)) {
    PortablePathValue(:final value) => value,
    _ => null,
  };
}
