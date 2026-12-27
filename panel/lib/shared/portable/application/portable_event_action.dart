import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_event_action.freezed.dart";

/// Whether an event could be sent and handled when it was last asked. It is
/// for showing only: sending passes every check again.
@freezed
sealed class ActionAvailability with _$ActionAvailability {
  const factory ActionAvailability.available() = ActionAvailable;

  /// Asked and not answered yet.
  const factory ActionAvailability.checking() = ActionChecking;

  const factory ActionAvailability.unavailable(String reason) =
      ActionUnavailable;
}

/// The event an emit action asks for, with every field read at one moment.
@Freezed(copyWith: false)
sealed class PortableEventAction with _$PortableEventAction {
  const factory PortableEventAction.ready(skir.DataValue event) =
      PortableEventReady;

  /// The value of [field] is missing or failed, so nothing can be sent.
  const factory PortableEventAction.missing(
    skir.EmitFieldValue field, {
    String? failure,
  }) = PortableEventMissing;
}

extension PortableEventActionReading on skir.EmitEventAction {
  PortableEventAction read(
    PortableExpressionResult Function(skir.ExpressionNode expression) evaluate,
  ) {
    final values = <skir.FieldValue>[];
    for (final field in fields) {
      switch (evaluate(field.value)) {
        case PortableExpressionAvailable(:final value):
          values.add(skir.FieldValue(name: field.name, value: value));
        case PortableExpressionUnavailable():
          return PortableEventAction.missing(field);
        case PortableExpressionFailed(:final message):
          return PortableEventAction.missing(field, failure: message);
      }
    }
    return PortableEventAction.ready(
      skir.DataValue.wrapNamed(
        skir.NamedValue(
          actualType: skir.NamedTypeUse(definition: event, arguments: const []),
          payload: skir.DataValue.createRecord(fields: values),
        ),
      ),
    );
  }

  /// Sends the event with the values [evaluate] gives now. An event that names
  /// a field to fill is an edit, so [readOnly] refuses it.
  Future<PortablePresentationWriteResult> send(
    PortableExpressionResult Function(skir.ExpressionNode expression) evaluate,
    PortablePresentationCapabilities capabilities, {
    required bool readOnly,
  }) async {
    switch (read(evaluate)) {
      case PortableEventMissing(:final field, :final failure):
        return _unavailable(failure ?? field.missingReason);
      case PortableEventReady(:final event):
        final into = event.destination;
        if (into != null && readOnly) return _unavailable(readOnlyDestination);
        final sent = into == null
            ? capabilities.emitEvent?.call(event)
            : capabilities.fillField?.call(event, into);
        return await sent ?? _unavailable("Engines cannot be reached here");
    }
  }
}

/// Why an event that fills a field cannot be sent from a read only editor.
const readOnlyDestination = "This field cannot be changed here";

extension MissingEventField on skir.EmitFieldValue {
  String get missingReason => switch (value) {
    skir.ExpressionNode_boundPathWrapper() =>
      "Only a field of a saved resource can be filled",
    _ => "The value of $name is missing",
  };
}

PortablePresentationWriteResult _unavailable(String message) =>
    PortablePresentationWriteResult.rejected([
      PortablePresentationDiagnostic(
        code: "event_unavailable",
        message: message,
        severity: skir.DiagnosticSeverity.error,
      ),
    ]);
