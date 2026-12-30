import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _now = DateTime.utc(2026, 10, 27, 12);

final _yesterday = _now.subtract(const Duration(days: 1));

void main() {
  group("a pending join request", () {
    final cases = {
      "expires in an hour": (
        expiresAt: _now.add(const Duration(hours: 1)),
        remaining: const Duration(hours: 1),
        expired: false,
      ),
      "expired an hour ago": (
        expiresAt: _now.subtract(const Duration(hours: 1)),
        remaining: Duration.zero,
        expired: true,
      ),
      "expires right now": (
        expiresAt: _now,
        remaining: Duration.zero,
        expired: true,
      ),
    };
    for (final MapEntry(key: name, value: expected) in cases.entries) {
      test("that $name has ${expected.remaining} left", () {
        withClock(Clock.fixed(_now), () {
          final request = userJoinRequest(
            "acme",
            requestedAt: _yesterday,
            expiresAt: expected.expiresAt,
          );

          expect(request.remainingDuration, expected.remaining);
          expect(request.isExpired, expected.expired);
        });
      });
    }
  });

  test("cleaning up drops expired requests and keeps the active ones in "
      "order", () async {
    await withClock(Clock.fixed(_now), () async {
      final first = userJoinRequest(
        "first",
        requestedAt: _yesterday,
        expiresAt: _now.add(_day),
      );
      final expired = userJoinRequest(
        "expired",
        requestedAt: _yesterday,
        expiresAt: _now.subtract(_day),
      );
      final last = userJoinRequest(
        "last",
        requestedAt: _yesterday,
        expiresAt: _now.add(_day),
      );
      final world = testWorld([
        signedIn(ada),
        userBackend(joinRequests: [first, expired, last]),
      ]);
      await world.initialized();
      world.watch(userJoinRequestsProvider);
      await world.container.read(userJoinRequestsProvider.future);

      world.container
          .read(userJoinRequestsProvider.notifier)
          .cleanupExpiredRequests();

      expect(world.container.read(userJoinRequestsProvider).value, [
        first,
        last,
      ]);
    });
  });

  final waits = {
    const Duration(days: 4, hours: 20): "They have 4 days to answer",
    const Duration(days: 1, hours: 2): "They have 1 day to answer",
    const Duration(hours: 5): "They have 5 hours to answer",
    const Duration(minutes: 20): "They have about an hour to answer",
  };
  for (final MapEntry(key: left, value: words) in waits.entries) {
    test("a request with $left left says \"$words\"", () {
      withClock(Clock.fixed(_now), () {
        final request = userJoinRequest("acme", expiresAt: _now.add(left));

        expect(request.timeToAnswer, words);
      });
    });
  }

  group("requesting to join", () {
    final submit = skir.SubmitUserJoinRequestRequest(
      code: skir.recordId("organization_join_code:any"),
    ).operation(userId: ada.id).subject;

    final refusals = {
      "an organization the user already belongs to": (
        skir.SubmitUserJoinRequestResponse.createAlreadyMemberError(),
        JoinRefusal.alreadyMember,
      ),
      "an organization the user already waits on": (
        skir.SubmitUserJoinRequestResponse.createPendingRequestExistsError(),
        JoinRefusal.alreadyAsked,
      ),
      "more organizations than the pending limit": (
        skir.SubmitUserJoinRequestResponse.createMaxPendingRequestsError(),
        JoinRefusal.waitsForTooMany,
      ),
      "a code that does not exist": (
        skir.SubmitUserJoinRequestResponse.createCodeNotFoundError(
          code: skir.recordId("organization_join_code:missing"),
        ),
        JoinRefusal.gone,
      ),
    };
    for (final MapEntry(key: name, value: (response, refusal))
        in refusals.entries) {
      test("$name is refused with its reason", () async {
        final world = testWorld([signedIn(ada), userBackend()]);
        world.nats.registerHandler(
          submit,
          (_) =>
              skir.SubmitUserJoinRequestResponse.serializer.toBytes(response),
        );
        await world.initialized();
        world.watch(userJoinRequestsProvider);
        await world.container.read(userJoinRequestsProvider.future);

        await expectLater(
          world.container
              .read(userJoinRequestsProvider.notifier)
              .requestToJoin("missing"),
          throwsA(refusal),
        );
        expect(
          await world.container.read(userJoinRequestsProvider.future),
          isEmpty,
        );
      });
    }

    test("asking with a code sends that code and shows the new "
        "request", () async {
      final created = userJoinRequest(
        "acme",
        requestedAt: _yesterday,
        expiresAt: _now.add(_day),
      );
      skir.RecordId? requested;
      final world = testWorld([signedIn(ada), userBackend()]);
      world.nats.registerHandler(submit, (bytes) {
        requested = skir.SubmitUserJoinRequestRequest.serializer
            .fromBytes(bytes)
            .code;
        return skir.SubmitUserJoinRequestResponse.serializer.toBytes(
          skir.SubmitUserJoinRequestResponse.createRequestMade(
            request: created,
            event: skir.UserJoinRequestsChanged(
              sequence: 2,
              changes: [skir.UserJoinRequestsChange.wrapAdd(created)],
            ),
          ),
        );
      });
      await world.initialized();
      world.watch(userJoinRequestsProvider);
      await world.container.read(userJoinRequestsProvider.future);

      final answer = await world.container
          .read(userJoinRequestsProvider.notifier)
          .requestToJoin("k3y");

      expect(answer, JoinAnswer.asked(created));
      expect(requested, skir.recordId("organization_join_code:k3y"));
      expect(world.container.read(userJoinRequestsProvider).value, [created]);
    });

    for (final (name, backend, known) in [
      (
        "still load",
        silentUserBackend,
        (AsyncValue<Object?> requests) => requests.isLoading,
      ),
      (
        "did not load",
        userBackend(),
        (AsyncValue<Object?> requests) => requests.hasError,
      ),
    ]) {
      test("asking with a code works while the own requests $name", () async {
        final created = userJoinRequest("acme", expiresAt: _now.add(_day));
        final world = testWorld([signedIn(ada), backend]);
        world.nats.registerHandler(
          submit,
          (_) => skir.SubmitUserJoinRequestResponse.serializer.toBytes(
            skir.SubmitUserJoinRequestResponse.createRequestMade(
              request: created,
              event: skir.UserJoinRequestsChanged(
                sequence: 2,
                changes: [skir.UserJoinRequestsChange.wrapAdd(created)],
              ),
            ),
          ),
        );
        await world.initialized();
        if (backend != silentUserBackend) {
          world.nats.registerHandler(
            skir.WatchUserJoinRequestsRequest()
                .operation(userId: ada.id)
                .subject,
            (_) => skir.WatchUserJoinRequestsResponse.serializer.toBytes(
              skir.WatchUserJoinRequestsResponse.createInternalError(),
            ),
          );
          world.container.invalidate(userJoinRequestsProvider);
        }
        world.watch(userJoinRequestsProvider);
        await world.container.eventually(
          userJoinRequestsProvider,
          known,
          description: "own requests that $name",
        );

        expect(
          await world.container
              .read(userJoinRequestsProvider.notifier)
              .requestToJoin("k3y"),
          JoinAnswer.asked(created),
        );
      });
    }
  });

  test("cancelling hides the request at once and brings it back when the "
      "server refuses", () async {
    final pending = userJoinRequest(
      "acme",
      requestedAt: _yesterday,
      expiresAt: DateTime.utc(2100),
    );
    final answer = Completer<skir.CancelUserJoinRequestResponse>();
    final world = testWorld([
      signedIn(ada),
      userBackend(joinRequests: [pending]),
    ]);
    world.nats.registerHandler(
      skir.CancelUserJoinRequestRequest(requestId: pending.requestId)
          .operation(userId: ada.id)
          .subject,
      (_) async => skir.CancelUserJoinRequestResponse.serializer.toBytes(
        await answer.future,
      ),
    );
    await world.initialized();
    world.watch(userJoinRequestsProvider);
    await world.container.read(userJoinRequestsProvider.future);

    final cancelling = world.container
        .read(userJoinRequestsProvider.notifier)
        .cancelRequest(pending.requestId);
    await world.container.eventually(
      userJoinRequestsProvider,
      (requests) => requests.value?.isEmpty ?? false,
      description: "the request hidden while the server has not answered",
    );

    answer.complete(
      skir.CancelUserJoinRequestResponse.createRequestNotFoundError(
        requestId: pending.requestId,
      ),
    );
    await expectLater(
      cancelling,
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, "code", 404)
            .having(
              (error) => error.message,
              "message",
              "Join Request not found",
            ),
      ),
    );
    await world.container.eventually(
      userJoinRequestsProvider,
      (requests) => requests.value?.contains(pending) ?? false,
      description: "the refused cancellation restoring the request",
    );
  });
}

const _day = Duration(days: 1);
