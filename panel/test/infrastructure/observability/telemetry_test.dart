import "package:dartastic_opentelemetry/testing.dart" show InMemorySpanExporter;
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const telemetry = NoopPanelTelemetry();
  final exported = InMemorySpanExporter();

  setUpAll(() async {
    await OTel.initialize(
      endpoint: "http://localhost:4318",
      serviceName: "typewriter-panel-test",
      enableMetrics: false,
      enableLogs: false,
      spanProcessor: SimpleSpanProcessor(exported),
    );
  });

  test("no-op NATS tracing sends no header", () async {
    final result = await telemetry.traceNats(
      subject: "test.subject",
      payloadSize: 3,
      operationName: "request",
      operation: (header) async {
        expect(header, isEmpty);
        return Uint8List.fromList([1, 2, 3]);
      },
    );

    expect(result, [1, 2, 3]);
  });

  test("no-op HTTP tracing sends no headers", () async {
    final response = await telemetry.traceHttp(
      method: "POST",
      uri: Uri.parse("https://example.com/path"),
      operation: (headers) async {
        expect(headers, isEmpty);
        return Response("ok", 200);
      },
    );

    expect(response.statusCode, 200);
  });

  test("OpenTelemetry tracing injects a valid NATS context", () async {
    final traced = OpenTelemetryPanelTelemetry();
    Map<String, String>? sent;

    await traced.traceNats(
      subject: "test.subject",
      payloadSize: 3,
      operationName: "request",
      operation: (header) async => sent = Map.of(header),
    );

    expect(sent, isNotNull, reason: "the request ran inside the trace");
    expect(
      sent!["traceparent"],
      matches(RegExp(r"^00-[0-9a-f]{32}-[0-9a-f]{16}-01$")),
    );
    expect(sent!["tracestate"], isNull);
  });

  for (final (name, create) in <(String, PanelTelemetry Function())>[
    ("no-op", () => telemetry),
    ("OpenTelemetry", OpenTelemetryPanelTelemetry.new),
  ]) {
    test("$name tracing rethrows operation errors unchanged", () async {
      final traced = create();
      final error = StateError("network failed");

      await expectLater(
        traced.traceNats<void>(
          subject: "test.subject",
          payloadSize: 0,
          operationName: "request",
          operation: (_) => Future<void>.error(error),
        ),
        throwsA(same(error)),
      );
      await expectLater(
        traced.traceHttp(
          method: "POST",
          uri: Uri.parse("https://example.com/path"),
          operation: (_) => Future<Response>.error(error),
        ),
        throwsA(same(error)),
      );
    });
  }

  /// The span and the log lines of one NATS request that ends with [error].
  Future<({Span span, List<String> log})> failedRequest(Object error) async {
    final log = <String>[];
    final previous = OTelLog.logFunction;
    OTelLog.logFunction = log.add;
    addTearDown(() => OTelLog.logFunction = previous);
    exported.clear();

    await expectLater(
      OpenTelemetryPanelTelemetry().traceNats<void>(
        subject: "test.subject",
        payloadSize: 0,
        operationName: "request",
        operation: (_) => Future<void>.error(error),
      ),
      throwsA(same(error)),
    );
    await OTel.tracerProvider().forceFlush();
    return (span: exported.spans.single, log: log);
  }

  test("a cancelled request ends as cancelled, without an error", () async {
    final (:span, :log) = await failedRequest(const TransferCancelled());

    expect(span.attributes.getBool("operation.cancelled"), isTrue);
    expect(span.status, SpanStatusCode.Unset);
    expect(span.spanEvents ?? const <SpanEvent>[], isEmpty);
    expect(log, isEmpty);
  });

  test("a failed request ends as an error", () async {
    final (:span, :log) = await failedRequest(StateError("network failed"));

    expect(span.attributes.getBool("operation.cancelled"), isNull);
    expect(span.status, SpanStatusCode.Error);
    expect(span.spanEvents!.single.name, "exception");
    expect(log.single, contains("network failed"));
  });

  test("an attempt keeps its trace id, and gives it to its requests", () async {
    String? attempt;
    Map<String, String>? sent;
    final traced = OpenTelemetryPanelTelemetry();
    await traced.traceAttempt(
      name: "attempt",
      operation: (traceId) async {
        attempt = traceId;
        await traced.traceHttp(
          method: "GET",
          uri: Uri.parse("https://example.com/path"),
          operation: (headers) async {
            sent = headers;
            return Response("", 200);
          },
        );
      },
    );
    expect(attempt, matches(RegExp(r"^[0-9a-f]{32}$")));
    expect(sent!["traceparent"], contains(attempt));
  });

  test("a failed attempt carries its trace id", () async {
    final error = StateError("network failed");
    String? attempt;
    await expectLater(
      OpenTelemetryPanelTelemetry().traceAttempt<void>(
        name: "attempt",
        operation: (traceId) {
          attempt = traceId;
          return Future.error(error);
        },
      ),
      throwsA(
        isA<TracedFailure>()
            .having((failure) => failure.cause, "cause", same(error))
            .having((failure) => failure.traceId, "trace", attempt),
      ),
    );
  });

  test("an attempt without tracing has no trace id", () async {
    final error = StateError("network failed");
    await expectLater(
      telemetry.traceAttempt<void>(
        name: "attempt",
        operation: (traceId) {
          expect(traceId, isNull);
          return Future.error(error);
        },
      ),
      throwsA(same(error)),
    );
  });

  test("disabled tracing starts the panel without an exporter", () async {
    final world = testWorld(const []);

    expect(
      await world.container.read(panelTelemetryProvider.future),
      isA<NoopPanelTelemetry>(),
    );
  });
}
