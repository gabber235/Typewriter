import "package:typewriter_panel/typewriter_panel.dart";

part "connection_problem.freezed.dart";

/// What gets a person out of a [ConnectionProblem].
enum ConnectionRemedy {
  /// Nothing they do. The panel tries again by itself.
  wait,

  /// Proving again who they are.
  signIn,

  /// The version of the panel that the server has now.
  update,

  /// Nobody knows. The panel tries again by itself, and we want to hear of it.
  unknown;

  /// Whether another attempt can end differently.
  bool get triesAgain => switch (this) {
    wait || unknown => true,
    signIn || update => false,
  };
}

/// Every way the panel can fail to get going, with the [code] people send us.
///
/// A code never changes its meaning and is never given to another cause. Its
/// first digit tells the [remedy].
enum ConnectionCause {
  /// Nothing answered at the address of the message server, or it broke off.
  serverUnavailable("TW-101", .wait),

  /// The message server, or the service that checks sign ins, took too long.
  serverTimeout("TW-102", .wait),

  /// The message server is there, but nothing behind it answers.
  nothingAnswers("TW-103", .wait),

  /// The connection ended with an error while it was in use.
  connectionLost("TW-104", .wait),

  /// The server ended the connection without telling why.
  connectionClosed("TW-105", .wait),

  /// What answered did not speak the way the message server does, or the
  /// address of it is wrong. The two agree on no version, so this tells nothing
  /// about the version of the panel.
  notUnderstood("TW-106", .wait),

  /// The connection failed in a way nobody foresaw.
  connectionUnknown("TW-109", .wait),

  /// The credentials of the connection could not be fetched.
  credentialsUnavailable("TW-111", .wait),

  /// The service with those credentials answered that it is broken.
  credentialsBroken("TW-112", .wait),

  /// The identity provider could not be reached.
  signInUnavailable("TW-121", .wait),

  /// The sign in was refused. A broken service behind it looks the same, since
  /// the message server passes on nothing but the refusal.
  signInRefused("TW-201", .signIn),

  /// The sign in was accepted once and is not any longer.
  signInEnded("TW-202", .signIn),

  /// The sign in is fine, and may not do what the panel needs.
  accessRefused("TW-203", .signIn),

  /// The server gave an answer that only a newer panel knows.
  newerServer("TW-301", .update),

  /// Tracing is on and could not start.
  tracingUnknown("TW-901", .unknown),

  /// The credentials failed to load in a way nobody foresaw.
  credentialsUnknown("TW-902", .unknown),

  /// The session failed to load in a way nobody foresaw.
  sessionUnknown("TW-903", .unknown);

  const ConnectionCause(this.code, this.remedy);

  final String code;
  final ConnectionRemedy remedy;
}

/// What the panel loads before it shows anything.
enum StartupStep { tracing, credentials, session }

/// Why the panel cannot get going, and what helps to find out more.
///
/// It holds nothing of the error itself, whose text can carry credentials or
/// the address of a person. [detail] comes from the fixed words below only.
@freezed
abstract class ConnectionProblem with _$ConnectionProblem {
  const factory ConnectionProblem({
    required ConnectionCause cause,
    required DateTime at,

    /// What we know beyond the [cause], such as "HTTP 503".
    String? detail,

    /// The trace of the attempt that failed, or null while tracing is off.
    String? traceId,

    /// The connection that failed, as the server knows it.
    String? session,
  }) = _ConnectionProblem;

  const ConnectionProblem._();

  /// Why the connection [failure] happened, or null [failure] when the server
  /// closed it without a reason.
  factory ConnectionProblem.ofConnection(
    NatsClientException? failure, {
    String? traceId,
    String? session,
  }) {
    final refusal = switch (failure?.cause) {
      NatsAuthenticationException(:final reason) => reason,
      _ => null,
    };
    return ConnectionProblem(
      cause: switch (failure?.kind) {
        null => .connectionClosed,
        .unavailable => switch (failure?.cause) {
          NatsConnectionException(cause: OidcException()) => .signInUnavailable,
          _ => .serverUnavailable,
        },
        .timeout => .serverTimeout,
        .noResponders => .nothingAnswers,
        .closed => .connectionLost,
        .protocol => .notUnderstood,
        .unknown => .connectionUnknown,
        .permission => .accessRefused,
        .authentication => switch (refusal) {
          .userExpired || .userRevoked || .accountExpired => .signInEnded,
          _ => .signInRefused,
        },
      },
      detail: refusal?.name ?? failure?.safeDescription,
      traceId: traceId,
      session: session,
      at: clock.now(),
    );
  }

  /// Why [step] of the start failed with [error].
  factory ConnectionProblem.ofStartup(StartupStep step, Object error) {
    final (:cause, :traceId) = TracedFailure.untraced(error);
    final (reason, detail) = switch (_innermost(cause)) {
      // The contract has an answer the panel does not know.
      ApiException(code: 422) when step == .credentials => (
        ConnectionCause.newerServer,
        null,
      ),
      ApiException(:final code) when step == .credentials => (
        ConnectionCause.credentialsBroken,
        "HTTP $code",
      ),
      // A request that reaches nobody is this on every platform.
      ClientException() || TimeoutException() => switch (step) {
        .tracing => (ConnectionCause.tracingUnknown, null),
        .credentials => (ConnectionCause.credentialsUnavailable, null),
        .session => (ConnectionCause.signInUnavailable, null),
      },
      _ => switch (step) {
        .tracing => (ConnectionCause.tracingUnknown, null),
        .credentials => (ConnectionCause.credentialsUnknown, null),
        .session => (ConnectionCause.sessionUnknown, null),
      },
    };
    return ConnectionProblem(
      cause: reason,
      detail: detail,
      traceId: traceId,
      at: clock.now(),
    );
  }

  /// What the identity provider client wrapped.
  static Object _innermost(Object error) => switch (error) {
    OidcException(kind: OidcTokenRefreshFailureKind.transient) =>
      ClientException("The identity provider did not answer"),
    OidcException(:final internalException?) => _innermost(internalException),
    _ => error,
  };

  /// What support needs of this, one thing a line.
  List<String> get supportLines => [
    "Code: ${cause.code} (${cause.name})",
    if (detail case final detail?) "Detail: $detail",
    if (traceId case final traceId?) "Trace: $traceId",
    if (session case final session?) "Connection: $session",
  ];
}
