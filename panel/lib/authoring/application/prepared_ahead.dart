import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "prepared_ahead.g.dart";

/// What the Realm was asked before a person said yes.
@immutable
final class AheadPreparation {
  const AheadPreparation({
    required this.capability,
    required this.invocation,
    required this.revision,
    required this.answer,
  });

  final skir.CapabilityId capability;
  final skir.OperationInvocation invocation;

  /// The state of the working copy the answer is about.
  final int revision;
  final Future<skir.AuthoringActionResult> answer;
}

/// Asks the Realm for an edit while a person still holds, so that it is there
/// the moment they let it happen. Asking changes nothing.
final class PreparedAhead {
  AheadPreparation? _asked;

  void ask({
    required RealmEditing workspace,
    required AuthoredResourceCommands commands,
    required skir.CapabilityId capability,
    required skir.OperationInvocation invocation,
  }) {
    final capture = workspace.captureOperationContext();
    final before = _asked;
    if (before != null &&
        before.capability == capability &&
        before.revision == capture.revision &&
        const ListEquality<skir.ResourceId>().equals(
          before.invocation.targets.toList(),
          invocation.targets.toList(),
        )) {
      return;
    }
    final fresh = skir.OperationInvocation(
      invocationId: skir.InvocationId(value: const Uuid().v4()),
      catalog: invocation.catalog,
      targets: invocation.targets,
      origin: invocation.origin,
    );
    final answer = commands.prepareAuthoringAction(
      skir.PrepareAuthoringActionRequest(
        invocation: fresh,
        action: skir.AuthoringAction.createOperation(
          capability: capability,
          input: null,
          choices: const [],
        ),
        context: capture.context,
        inputRevision: 0,
      ),
    );
    _asked = AheadPreparation(
      capability: capability,
      invocation: fresh,
      revision: capture.revision,
      // Nobody may ever ask for it, and whoever does hears of a failure then.
      answer: answer..ignore(),
    );
  }

  /// Hands over what was asked for [capability] on [targets], once, and only
  /// while [workspace] is still as it was then.
  AheadPreparation? take(
    RealmEditing workspace,
    skir.CapabilityId capability,
    Iterable<skir.ResourceId> targets,
  ) {
    final asked = _asked;
    _asked = null;
    return asked != null &&
            asked.capability == capability &&
            asked.revision == workspace.workspace.revision &&
            const ListEquality<skir.ResourceId>().equals(
              asked.invocation.targets.toList(),
              targets.toList(),
            )
        ? asked
        : null;
  }
}

@Riverpod(keepAlive: true)
PreparedAhead preparedAhead(Ref ref, AuthoringScope scope) => PreparedAhead();
