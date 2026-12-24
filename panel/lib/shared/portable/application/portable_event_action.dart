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

  /// Sends the event through [emit] with the values [context] holds now.
  Future<PortablePresentationWriteResult> send(
    PortableExpressionResult Function(skir.ExpressionNode expression) evaluate,
    Future<PortablePresentationWriteResult> Function(skir.DataValue event)?
    emit,
  ) async => switch (read(evaluate)) {
    PortableEventReady(:final event) when emit != null => await emit(event),
    PortableEventReady() => _unavailable("Engines cannot be reached here"),
    PortableEventMissing(:final field, :final failure) => _unavailable(
      failure ?? "The value of ${field.name} is missing",
    ),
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
