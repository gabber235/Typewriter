import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("every code is one cause, and its first digit tells the remedy", () {
    final codes = [for (final cause in ConnectionCause.values) cause.code];
    expect(codes.toSet(), hasLength(codes.length));
    for (final ConnectionCause(:code, :remedy) in ConnectionCause.values) {
      expect(code, matches(RegExp(r"^TW-\d{3}$")));
      expect(code[3], switch (remedy) {
        ConnectionRemedy.wait => "1",
        ConnectionRemedy.signIn => "2",
        ConnectionRemedy.update => "3",
        ConnectionRemedy.unknown => "9",
      }, reason: code);
    }
  });

  test("every kind of connection failure has a cause of its own", () {
    ConnectionCause causeOf(NatsClientException? failure) =>
        ConnectionProblem.ofConnection(failure).cause;
    final causes = {
      causeOf(null),
      for (final kind in NatsFailureKind.values)
        causeOf(NatsClientException(kind: kind, message: "")),
    };
    expect(causes, hasLength(NatsFailureKind.values.length + 1));
  });

  for (final (reason, cause) in [
    (
      NatsAuthenticationFailure.authorizationViolation,
      ConnectionCause.signInRefused,
    ),
    (NatsAuthenticationFailure.userExpired, ConnectionCause.signInEnded),
    (NatsAuthenticationFailure.userRevoked, ConnectionCause.signInEnded),
    (NatsAuthenticationFailure.accountExpired, ConnectionCause.signInEnded),
  ]) {
    test("a sign in the server rejects with ${reason.name} is $cause", () {
      final problem = ConnectionProblem.ofConnection(
        NatsClientException(
          kind: NatsFailureKind.authentication,
          message: "",
          cause: NatsAuthenticationException("", reason: reason),
        ),
      );
      expect(problem.cause, cause);
      expect(problem.detail, reason.name);
    });
  }

  test("a sign in nobody could renew is not a server out of reach", () {
    const failure = NatsClientException(
      kind: NatsFailureKind.unavailable,
      message: "",
      cause: NatsConnectionException(
        "",
        cause: OidcException("", kind: OidcTokenRefreshFailureKind.transient),
      ),
    );
    expect(
      ConnectionProblem.ofConnection(failure).cause,
      ConnectionCause.signInUnavailable,
    );
  });

  for (final (name, step, error, cause)
      in <(String, StartupStep, Object, ConnectionCause)>[
        (
          "credentials nobody answers for",
          StartupStep.credentials,
          ClientException("no route"),
          ConnectionCause.credentialsUnavailable,
        ),
        (
          "credentials that take too long",
          StartupStep.credentials,
          TimeoutException("slow"),
          ConnectionCause.credentialsUnavailable,
        ),
        (
          "a broken credential service",
          StartupStep.credentials,
          const ApiException(code: 503, message: ""),
          ConnectionCause.credentialsBroken,
        ),
        (
          "an answer only a newer panel knows",
          StartupStep.credentials,
          ApiException.unknownResponseMessage(),
          ConnectionCause.newerServer,
        ),
        (
          "credentials that cannot be read",
          StartupStep.credentials,
          const FormatException("garbage"),
          ConnectionCause.credentialsUnknown,
        ),
        (
          "an identity provider out of reach",
          StartupStep.session,
          ClientException("no route"),
          ConnectionCause.signInUnavailable,
        ),
        (
          "an identity provider out of reach, as its client wraps it",
          StartupStep.session,
          OidcException("", internalException: ClientException("no route")),
          ConnectionCause.signInUnavailable,
        ),
        (
          "any other session failure",
          StartupStep.session,
          StateError("broken"),
          ConnectionCause.sessionUnknown,
        ),
        (
          "tracing that cannot start",
          StartupStep.tracing,
          StateError("no endpoint"),
          ConnectionCause.tracingUnknown,
        ),
      ]) {
    test("$name is ${cause.name}, also inside a trace", () {
      expect(ConnectionProblem.ofStartup(step, error).cause, cause);
      final traced = ConnectionProblem.ofStartup(
        step,
        TracedFailure(error, "trace"),
      );
      expect(traced.cause, cause);
      expect(traced.traceId, "trace");
    });
  }

  test("no text of an error reaches what a person sends us", () {
    const secret = "super-secret-token";
    final problems = [
      for (final kind in NatsFailureKind.values)
        ConnectionProblem.ofConnection(
          NatsClientException(kind: kind, message: secret, cause: secret),
        ),
      for (final step in StartupStep.values)
        for (final error in [
          StateError(secret),
          ClientException(secret, Uri.parse("https://$secret.test")),
          const ApiException(code: 500, message: secret),
          OidcException(secret, extra: {"token": secret}),
        ])
          ConnectionProblem.ofStartup(step, error),
    ];
    for (final problem in problems) {
      expect(problem.supportLines.join("\n"), isNot(contains(secret)));
    }
  });
}
