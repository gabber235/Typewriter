import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("only a refusal for lack of access counts as lost access", () async {
    final world = testWorld([signedIn(ada, organization: acme), realm()]);
    Object? error;
    final candidates = RealmOperationCandidates(
      editing: await world.openRealmEditing(),
      read: (_) async => switch (error) {
        final thrown? => Error.throwWithStackTrace(thrown, StackTrace.current),
        null => skir.ReadCollectionResponse.createRows(
          rows: const [],
          total: 0,
        ),
      },
      definition: skir.SearchCapabilityDefinition.defaultInstance,
      invocation: skir.OperationInvocation.defaultInstance,
    );
    addTearDown(candidates.dispose);
    Future<({bool failed, bool lostAccess})> searchWith(Object? thrown) async {
      error = thrown;
      candidates.search("");
      await pumpEventQueue();
      return (
        failed: candidates.failure != null,
        lostAccess: candidates.lostAccess,
      );
    }

    expect(
      await searchWith(
        const NatsClientException(
          kind: NatsFailureKind.permission,
          message: "refused",
        ),
      ),
      (failed: true, lostAccess: true),
    );
    expect(await searchWith(StateError("The link dropped")), (
      failed: true,
      lostAccess: false,
    ));
    expect(await searchWith(null), (failed: false, lostAccess: false));
  });
}
