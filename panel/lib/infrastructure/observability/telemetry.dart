import "package:typewriter_panel/typewriter_panel.dart";

part "telemetry.g.dart";

/// A failure with the trace it happened in, so whoever helps can look it up.
///
/// It exists only while tracing is on. Use [untraced] to branch on what went
/// wrong, which works for a failure without a trace as well.
final class TracedFailure implements Exception {
  const TracedFailure(this.cause, this.traceId);

  /// What went wrong, unchanged.
  final Object cause;
  final String traceId;

  /// What went wrong in [error], and its trace when it has one.
  static ({Object cause, String? traceId}) untraced(Object error) =>
      switch (error) {
        TracedFailure(:final cause, :final traceId) => (
          cause: cause,
          traceId: traceId,
        ),
        _ => (cause: error, traceId: null),
      };

  @override
  String toString() => "$cause";
}

/// An operation its caller stopped on purpose, which is no failure.
///
/// It still reaches the caller as an exception, but [PanelTelemetry.traceNats]
/// ends its span as cancelled and logs no error.
abstract interface class OperationCancelled implements Exception {}

/// Observability boundary for outbound panel calls.
///
/// Implementations add trace context to the headers passed to [operation]. The
/// operation remains responsible for the actual request, so telemetry cannot
/// change payload ownership or transport lifecycle. The no op implementation
/// preserves the same callback contract when tracing is disabled.
abstract interface class PanelTelemetry {
  /// Traces one NATS request or publication and injects its context headers.
  ///
  /// [payloadSize] is recorded as metadata only. The callback receives headers
  /// for the current attempt and its result or error is returned unchanged. An
  /// [OperationCancelled] ends the span as cancelled, any other error as failed.
  Future<T> traceNats<T>({
    required String subject,
    required int payloadSize,
    required String operationName,
    required Future<T> Function(Map<String, String> headers) operation,
  });

  /// Traces one HTTP operation and injects its context headers. HTTP status
  /// handling remains with the caller because status is response data here.
  Future<Response> traceHttp({
    required String method,
    required Uri uri,
    required Future<Response> Function(Map<String, String> headers) operation,
  });

  /// Traces one attempt to get the panel going, with every request in it.
  ///
  /// [operation] receives the id of the trace at once, or null while tracing is
  /// off. An error of a traced attempt becomes a [TracedFailure]. Only the type
  /// of the error is recorded, since credentials pass through these attempts.
  Future<T> traceAttempt<T>({
    required String name,
    required Future<T> Function(String? traceId) operation,
    Map<String, Object> attributes = const {},
  });
}

/// Preserves outbound call behavior when telemetry is disabled.
final class NoopPanelTelemetry implements PanelTelemetry {
  const NoopPanelTelemetry();

  @override
  Future<T> traceNats<T>({
    required String subject,
    required int payloadSize,
    required String operationName,
    required Future<T> Function(Map<String, String> headers) operation,
  }) => operation(const {});

  @override
  Future<Response> traceHttp({
    required String method,
    required Uri uri,
    required Future<Response> Function(Map<String, String> headers) operation,
  }) => operation(const {});

  @override
  Future<T> traceAttempt<T>({
    required String name,
    required Future<T> Function(String? traceId) operation,
    Map<String, Object> attributes = const {},
  }) => operation(null);
}

/// Emits outbound panel spans and W3C trace context through OpenTelemetry.
///
/// This adapter owns span attributes and propagation only. NATS and HTTP
/// clients still own connection, response, and retry semantics.
final class OpenTelemetryPanelTelemetry implements PanelTelemetry {
  OpenTelemetryPanelTelemetry()
    : _tracer = OTel.tracer(),
      _propagator = W3CTraceContextPropagator();

  final Tracer _tracer;
  final W3CTraceContextPropagator _propagator;

  Map<String, String> _headers() {
    final headers = <String, String>{};
    _propagator.inject(Context.current, headers, _MapTextMapSetter(headers));
    if (headers["tracestate"]?.isEmpty ?? false) {
      headers.remove("tracestate");
    }
    return headers;
  }

  @override
  Future<T> traceNats<T>({
    required String subject,
    required int payloadSize,
    required String operationName,
    required Future<T> Function(Map<String, String> headers) operation,
  }) async {
    // The tracer logs and records everything thrown inside the span as an
    // error, so a cancellation is thrown again only after the span ended.
    final finish = await _tracer.startActiveSpanAsync<T Function()>(
      name: "nats $operationName",
      kind: SpanKind.producer,
      attributes: Attributes.of({
        "messaging.system": "nats",
        "messaging.operation.name": operationName,
        "messaging.operation.type": "send",
        "messaging.destination.name": subject,
        "messaging.message.body.size": payloadSize,
      }),
      fn: (span) async {
        try {
          final result = await operation(_headers());
          return () => result;
        } on OperationCancelled catch (error, stackTrace) {
          span.setBoolAttribute("operation.cancelled", true);
          return () => Error.throwWithStackTrace(error, stackTrace);
        }
      },
    );
    return finish();
  }

  @override
  Future<Response> traceHttp({
    required String method,
    required Uri uri,
    required Future<Response> Function(Map<String, String> headers) operation,
  }) => _tracer.startActiveSpanAsync(
    name: "$method ${uri.path}",
    kind: SpanKind.client,
    attributes: Attributes.of({
      "http.request.method": method,
      "server.address": uri.host,
      "url.path": uri.path,
    }),
    fn: (span) async {
      final response = await operation(_headers());
      span.setIntAttribute("http.response.status_code", response.statusCode);
      if (response.statusCode >= 400) {
        span.setStatus(SpanStatusCode.Error);
      }
      return response;
    },
  );

  @override
  Future<T> traceAttempt<T>({
    required String name,
    required Future<T> Function(String? traceId) operation,
    Map<String, Object> attributes = const {},
  }) async {
    String? traceId;
    try {
      return await _tracer.startActiveSpanAsync(
        name: name,
        kind: SpanKind.client,
        attributes: Attributes.of(attributes),
        exceptionOptions: SpanExceptionOptions(
          exceptionSanitizer: (error, _) => SanitizedSpanException(
            type: "${error.runtimeType}",
            message: "The attempt failed",
          ),
        ),
        fn: (span) => operation(traceId = span.spanContext.traceId.hexString),
      );
    } on Object catch (error, stackTrace) {
      final trace = traceId;
      Error.throwWithStackTrace(
        trace == null ? error : TracedFailure(error, trace),
        stackTrace,
      );
    }
  }
}

final class _MapTextMapSetter implements TextMapSetter<String> {
  const _MapTextMapSetter(this._carrier);

  final Map<String, String> _carrier;

  @override
  void set(String key, String value) => _carrier[key] = value;
}

@Riverpod(keepAlive: true, retry: noAutomaticRetry)
/// Initializes the process wide tracing exporter and exposes the panel tracer.
///
/// Disabled tracing returns [NoopPanelTelemetry] without validating or opening
/// an exporter. Enabled tracing requires an absolute endpoint because an
/// exporter cannot deliver spans to a relative browser or server path.
Future<PanelTelemetry> panelTelemetry(Ref ref) async {
  final config = AppConfig.telemetry;
  if (!config.enabled) return const NoopPanelTelemetry();

  final endpoint = Uri.tryParse(config.tracesEndpoint);
  if (endpoint == null || !endpoint.hasScheme || endpoint.host.isEmpty) {
    throw StateError("A valid OTLP traces endpoint is required");
  }

  // TODO: Reassess Dartastic maturity, web support, and dependency pinning.
  // TODO: Define production sampling, authenticated ingestion, and limits.
  // TODO: Review concrete NATS subjects for cardinality and identifier privacy.
  // TODO: Add app lifecycle flush and shutdown if this pilot is retained.
  await _initializeOnce(config.tracesEndpoint);
  return OpenTelemetryPanelTelemetry();
}

/// The process wide OpenTelemetry setup, started by the first container that
/// needs it.
///
/// OTel allows one initialization per process and throws on a second one,
/// while every panel launch (each end to end scenario, for one) builds a new
/// provider container. Every container therefore shares this one setup.
Future<void>? _initialized;

Future<void> _initializeOnce(String tracesEndpoint) =>
    _initialized ??= OTel.initialize(
      endpoint: tracesEndpoint,
      serviceName: "typewriter-panel",
      enableMetrics: false,
      enableLogs: false,
      sampler: const AlwaysOnSampler(),
    );

/// Exports the spans the panel still buffers.
///
/// Does nothing while telemetry was never initialized. The end to end harness
/// calls it when each scenario ends, so a scenario's spans reach the collector
/// before the stack stops.
Future<void> flushTelemetry() async {
  final initialized = _initialized;
  if (initialized == null) return;
  await initialized;
  await OTel.tracerProvider().forceFlush();
}
