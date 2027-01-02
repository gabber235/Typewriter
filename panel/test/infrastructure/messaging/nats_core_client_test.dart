import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _seed = "SUAKYRHVIOREXV7EUZTBHUHL7NUMHPMAS7QMDU3GTIUWEI5LDNOXD43IZY";

Future<String?> _nobody() async => null;

Future<String?> _refused() async =>
    throw const OidcInteractionRequiredException(message: "sign in again");

const _configuration = NatsClientConfiguration(
  username: "Fixture",
  accessToken: _nobody,
  url: "nats://fixture:4222",
  seed: "fixture-seed",
  requestInboxPrefix: "_INBOX.fixture.session",
  actorId: "fixture-user",
  organizationId: "fixture-organization",
  connectionSession: "0123456789abcdef0123456789abcdef",
);

void main() {
  group("signing in at the server", () {
    Future<NatsConnectCredentials> signIn(NatsAuthentication authentication) =>
        authentication.authenticate(
          NatsAuthContext(
            serverInfo: const {},
            nonce: null,
            deadline: DateTime.utc(2100),
            cancelled: Completer<void>().future,
          ),
        );

    NatsAuthentication withToken(Future<String?> Function() accessToken) =>
        signInAuthentication(
          NatsClientConfiguration(
            url: "nats://fixture:4222",
            seed: _seed,
            jwt: "sentinel",
            username: "Ada",
            connectNkey: "qualifier",
            accessToken: accessToken,
            requestInboxPrefix: "_INBOX.fixture.session",
            actorId: "fixture-user",
            organizationId: null,
            connectionSession: "0123456789abcdef0123456789abcdef",
          ),
        );

    test("carries the token of that moment at every attempt", () async {
      var token = "first";
      final authentication = withToken(() async => token);
      expect((await signIn(authentication)).toConnectFields(), {
        "user": "Ada",
        "pass": "first",
        "jwt": "sentinel",
        "nkey": "qualifier",
      });

      token = "renewed";
      expect((await signIn(authentication)).password, "renewed");
    });

    for (final (name, accessToken) in [
      ("the identity provider refuses to renew", _refused),
      ("nobody is signed in anymore", _nobody),
    ]) {
      test("ends when $name", () async {
        await expectLater(
          signIn(withToken(accessToken)),
          throwsA(
            isA<NatsAuthenticationException>().having(
              (error) => error.reason,
              "reason",
              NatsAuthenticationFailure.userExpired,
            ),
          ),
        );
      });
    }

    test("is tried again when the identity provider does not answer", () async {
      const cause = OidcException(
        "no answer",
        kind: OidcTokenRefreshFailureKind.transient,
      );
      await expectLater(
        signIn(withToken(() async => throw cause)),
        throwsA(
          isA<NatsConnectionException>().having(
            (error) => error.cause,
            "cause",
            same(cause),
          ),
        ),
      );
    });
  });

  test(
    "initial failure retains cause and stack without exposing its text",
    () async {
      final cause = StateError("super-secret-token");
      final causeStackTrace = StackTrace.current;
      final client = NatsCoreClient.fromConnectionFuture(
        Future<NatsConnection>.error(cause, causeStackTrace),
        configuration: _configuration,
      );
      addTearDown(client.close);

      final failed = await client.connectionStateChanges.firstWhere(
        (connectionState) => connectionState is NatsFailed,
      ) as NatsFailed;

      expect(failed.failure.kind, NatsFailureKind.unknown);
      expect(failed.failure.message, "Unexpected NATS client failure");
      expect(failed.failure.cause, same(cause));
      expect(failed.failure.causeStackTrace, same(causeStackTrace));
      expect(failed.failure.toString(), isNot(contains("super-secret-token")));
      expect(client.connectionState, same(failed));
    },
  );

  test(
    "connection failure remains unavailable and preserves its cause and stack",
    () async {
      const error = NatsConnectionException("Transport closed");
      final stackTrace = StackTrace.current;
      final client = NatsCoreClient.fromConnectionFuture(
        Future<NatsConnection>.error(error, stackTrace),
        configuration: _configuration,
      );
      addTearDown(client.close);

      final failed = await client.connectionStateChanges.firstWhere(
        (state) => state is NatsFailed,
      ) as NatsFailed;

      expect(failed.failure.kind, NatsFailureKind.unavailable);
      expect(failed.failure.cause, same(error));
      expect(failed.failure.causeStackTrace, same(stackTrace));
    },
  );

  test("nonstandard cause stack cannot prevent failure state", () async {
    final error = NatsAuthenticationException(
      "authentication rejected",
      causeStackTrace: StackTrace.fromString("<asynchronous suspension>"),
    );
    final client = NatsCoreClient.fromConnectionFuture(
      Future<NatsConnection>.error(error, StackTrace.current),
      configuration: _configuration,
    );
    addTearDown(client.close);

    await pumpEventQueue();

    expect(client.connectionState, isA<NatsFailed>());
    final failed = client.connectionState as NatsFailed;
    expect(failed.failure.kind, NatsFailureKind.authentication);
    expect(failed.failure.cause, same(error));
  });

  test("a slow sign in service is no refused sign in", () async {
    final client = NatsCoreClient.fromConnectionFuture(
      Future<NatsConnection>.error(
        const NatsAuthenticationException(
          "Authentication Timeout",
          reason: NatsAuthenticationFailure.authenticationTimeout,
        ),
        StackTrace.current,
      ),
      configuration: _configuration,
    );
    addTearDown(client.close);

    await pumpEventQueue();

    expect(
      client.connectionState,
      isA<NatsFailed>().having(
        (state) => state.failure.kind,
        "kind",
        NatsFailureKind.timeout,
      ),
    );
  });

  test("explicit close remains closed when initial connection fails", () async {
    final connection = Completer<NatsConnection>();
    final client = NatsCoreClient.fromConnectionFuture(
      connection.future,
      configuration: _configuration,
    );

    final close = client.close();
    connection.completeError(StateError("late failure"), StackTrace.current);
    await close;

    expect(client.connectionState, isA<NatsClosed>());
  });

  test("failure listener can close the client", () async {
    final connection = Completer<NatsConnection>();
    final client = NatsCoreClient.fromConnectionFuture(
      connection.future,
      configuration: _configuration,
    );
    final states = <NatsConnectionState>[];
    final closeCompleted = Completer<void>();
    final subscription = client.connectionStateChanges.listen((state) {
      states.add(state);
      if (state is NatsFailed) {
        client.close().then(
          closeCompleted.complete,
          onError: closeCompleted.completeError,
        );
      }
    });
    addTearDown(subscription.cancel);

    connection.completeError(StateError("rejected"), StackTrace.current);
    await closeCompleted.future;

    expect(states, [isA<NatsFailed>(), isA<NatsClosed>()]);
    expect(client.connectionState, isA<NatsClosed>());
  });

  test("close waits for an acquiring persistent subscription", () async {
    final connection = Completer<NatsConnection>();
    final acquisition = Completer<NatsSubscription>();
    final subscription = await FakeNatsClient().subscribe(
      "cloud.from.fixture.changed",
    );
    final client = NatsCoreClient.fromConnectionFuture(
      connection.future,
      configuration: _configuration,
      persistentOpener: (stream, consumer, filter) => acquisition.future,
    );

    final acquiring = client.subscribePersistent(
      "TYPEWRITER_FIXTURE",
      "TW_fixture",
      "cloud.from.fixture.changed",
    );
    final closing = client.close();
    acquisition.complete(subscription);
    expect(await acquiring, same(subscription));
    connection.completeError(StateError("fixture connection ended"));
    await closing;

    expect(subscription.unsubscribes, 1);
    expect(client.connectionState, isA<NatsClosed>());
  });

  final transportFailures = <(String, Object, NatsFailureKind)>[
    (
      "a denied permission",
      NatsPermissionException(
        serverMessage: "Permissions Violation for Publish",
        operation: NatsPermissionOperation.publish,
      ),
      NatsFailureKind.permission,
    ),
    (
      "no responders",
      const NatsNoRespondersException(),
      NatsFailureKind.noResponders,
    ),
    (
      "a closed connection",
      const NatsClosedException(),
      NatsFailureKind.closed,
    ),
    ("a timeout", NatsTimeoutException("connect"), NatsFailureKind.timeout),
    (
      "a protocol violation",
      const NatsProtocolException("unexpected frame"),
      NatsFailureKind.protocol,
    ),
  ];
  for (final (name, error, kind) in transportFailures) {
    test("$name fails the connection as ${kind.name}", () async {
      final client = NatsCoreClient.fromConnectionFuture(
        Future<NatsConnection>.error(error),
        configuration: _configuration,
      );

      final failed = await client.connectionStateChanges.firstWhere(
        (state) => state is NatsFailed,
      ) as NatsFailed;

      expect(failed.failure.kind, kind);
      expect(failed.failure.cause, same(error));
    });
  }

  test("a closed client refuses every operation as closed", () async {
    final client = NatsCoreClient.fromConnectionFuture(
      Future<NatsConnection>.error(StateError("no server in this test")),
      configuration: _configuration,
    );
    await client.close();
    final refusedAsClosed = throwsA(
      isA<NatsClientException>().having(
        (error) => error.kind,
        "kind",
        NatsFailureKind.closed,
      ),
    );

    await expectLater(
      client.request("subject", Uint8List(1), limits: transportLimits),
      refusedAsClosed,
    );
    await expectLater(client.publish("subject", Uint8List(1)), refusedAsClosed);
    await expectLater(client.subscribe("subject"), refusedAsClosed);
    await expectLater(
      client.subscribePersistent("TYPEWRITER_FIXTURE", "TW_fixture", "subject"),
      refusedAsClosed,
    );
  });

  test("a request cancelled while connecting stops at once", () async {
    final connection = Completer<NatsConnection>();
    final client = NatsCoreClient.fromConnectionFuture(
      connection.future,
      configuration: _configuration,
    );
    addTearDown(() {
      // Closing waits until the attempt to connect ended.
      connection.completeError(StateError("no server in this test"));
      return client.close();
    });
    final cancelled = Completer<void>();
    Object? failure;
    unawaited(
      client
          .request(
            "subject",
            Uint8List(1),
            limits: transportLimits,
            cancelled: cancelled.future,
          )
          .then<void>((_) {}, onError: (Object error) => failure = error),
    );

    await pumpEventQueue();
    expect(failure, isNull, reason: "the request waits for the connection");
    cancelled.complete();
    await pumpEventQueue();

    expect(failure, isA<TransferCancelled>());
  });

  group("a named consumer", () {
    test("has one subscription owner at a time", () async {
      var opened = 0;
      final client = NatsCoreClient.fromConnectionFuture(
        Future<NatsConnection>.error(StateError("no server in this test")),
        configuration: _configuration,
        persistentOpener: (stream, consumer, filter) async {
          opened++;
          return FakeNatsClient().subscribe("cloud.from.fixture.changed");
        },
      );
      addTearDown(client.close);
      await client.subscribePersistent(
        "TYPEWRITER_FIXTURE",
        "TW_fixture",
        "cloud.from.fixture.changed",
      );

      await expectLater(
        client.subscribePersistent(
          "TYPEWRITER_FIXTURE",
          "TW_fixture",
          "cloud.from.fixture.changed",
        ),
        throwsA(isA<StateError>()),
      );
      expect(opened, 1);
    });

    test("is free again after a failed acquisition", () async {
      const unavailable = NatsClientException(
        kind: NatsFailureKind.unavailable,
        message: "The stream is not reachable",
      );
      var attempts = 0;
      final subscription = await FakeNatsClient().subscribe(
        "cloud.from.fixture.changed",
      );
      final client = NatsCoreClient.fromConnectionFuture(
        Future<NatsConnection>.error(StateError("no server in this test")),
        configuration: _configuration,
        persistentOpener: (stream, consumer, filter) async {
          attempts++;
          if (attempts == 1) throw unavailable;
          return subscription;
        },
      );
      addTearDown(client.close);

      await expectLater(
        client.subscribePersistent(
          "TYPEWRITER_FIXTURE",
          "TW_fixture",
          "cloud.from.fixture.changed",
        ),
        throwsA(same(unavailable)),
      );
      expect(
        await client.subscribePersistent(
          "TYPEWRITER_FIXTURE",
          "TW_fixture",
          "cloud.from.fixture.changed",
        ),
        same(subscription),
      );
    });
  });
}
