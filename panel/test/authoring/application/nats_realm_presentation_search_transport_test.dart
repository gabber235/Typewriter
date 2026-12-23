import "package:fake_async/fake_async.dart";
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("cancels the realm search while its first answer is awaited", () async {
    final realm = await _SearchingRealm.open(answers: false);
    final tab = realm.openTab();
    await pumpEventQueue();
    expect(realm.searches, hasLength(1));

    unawaited(tab.close());
    await pumpEventQueue();

    expect(realm.canceled, realm.searches);
  });

  test("cancels a running realm search that already sent results", () async {
    final realm = await _SearchingRealm.open();
    final tab = realm.openTab();
    await pumpEventQueue();
    expect(tab.updates, hasLength(1));

    await tab.close();

    expect(realm.canceled, realm.searches);
    expect(realm.nats.connection.subscriptionSubjects, isEmpty);
  });

  test("tabs with one subscription ID receive only their own rows and are "
      "cancelled apart", () async {
    final realm = await _SearchingRealm.open();
    final first = realm.openTab();
    await pumpEventQueue();
    final second = realm.openTab();
    await pumpEventQueue();
    final [firstSearch, secondSearch] = realm.searches;
    expect(firstSearch, isNot(secondSearch));

    realm
      ..send(firstSearch, 1, rows: ["alex"])
      ..send(secondSearch, 1, rows: ["bo"]);
    await pumpEventQueue();
    expect(first.rows, ["alex"]);
    expect(second.rows, ["bo"]);

    await first.close();
    realm.send(secondSearch, 2, rows: ["cy"]);
    await pumpEventQueue();

    expect(realm.canceled, [firstSearch]);
    expect(second.rows, ["bo", "cy"]);
  });

  test("steps add up to complete snapshots, and the last one closes the "
      "search without cancelling it", () async {
    final realm = await _SearchingRealm.open();
    final tab = realm.openTab();
    await pumpEventQueue();

    realm
      ..send(realm.searches.single, 1, rows: ["alex"])
      ..send(realm.searches.single, 2, rows: ["bo"])
      ..send(realm.searches.single, 3, status: _ready);
    await pumpEventQueue();

    expect(tab.updates.map((update) => update.rows), [
      <String>[],
      ["alex"],
      ["alex", "bo"],
      ["alex", "bo"],
    ]);
    expect(tab.updates.last.status, _ready);
    expect(tab.isDone, isTrue);
    expect(realm.canceled, isEmpty);
    expect(realm.nats.connection.subscriptionSubjects, isEmpty);
  });

  test("a finished search does not run again after a reconnect", () async {
    final realm = await _SearchingRealm.open();
    realm.openTab();
    await pumpEventQueue();
    realm.send(realm.searches.single, 1, status: _ready);
    await pumpEventQueue();

    realm.nats
      ..disconnect()
      ..reconnect();
    await pumpEventQueue();

    expect(realm.searches, hasLength(1));
  });

  test("a reconnect builds the rows again instead of adding to the old "
      "ones", () async {
    final realm = await _SearchingRealm.open();
    final tab = realm.openTab();
    await pumpEventQueue();
    realm.send(realm.searches.single, 1, rows: ["alex"]);
    await pumpEventQueue();

    realm.nats
      ..disconnect()
      ..reconnect();
    await pumpEventQueue();
    realm
      ..send(realm.searches.last, 1, rows: ["alex"])
      ..send(realm.searches.last, 2, rows: ["bo"], status: _ready);
    await pumpEventQueue();

    expect(tab.rows, ["alex", "bo"]);
    expect(tab.updates.last.status, _ready);
  });

  test("a lost step starts the search over at a new address, where late "
      "steps of the old one never arrive", () async {
    final realm = await _SearchingRealm.open();
    final tab = realm.openTab();
    await pumpEventQueue();
    final lost = realm.searches.single;

    realm
      ..send(lost, 1, rows: ["alex"])
      ..send(lost, 3, status: _ready);
    await pumpEventQueue();

    expect(tab.updates.map((update) => update.status), isNot(contains(_ready)));
    expect(realm.canceled, [lost]);
    expect(realm.searches, hasLength(2));
    final restarted = realm.searches.last;
    expect(restarted, isNot(lost));

    realm
      ..send(restarted, 1, rows: ["alex"])
      ..send(lost, 2, rows: ["late"])
      ..send(restarted, 2, rows: ["bo"], status: _ready);
    await pumpEventQueue();

    expect(tab.rows, ["alex", "bo"]);
    expect(tab.isDone, isTrue);
  });

  test("a search that loses steps again ends with an error", () async {
    final realm = await _SearchingRealm.open();
    final tab = realm.openTab();
    await pumpEventQueue();

    realm.send(realm.searches.last, 2, rows: ["alex"]);
    await pumpEventQueue();
    realm.send(realm.searches.last, 2, rows: ["alex"]);
    await pumpEventQueue();

    expect(tab.updates.last.failure, contains("kept losing results"));
    expect(tab.isDone, isTrue);
    expect(realm.searches, hasLength(2));
    expect(realm.canceled, realm.searches);
  });

  test("a search whose last step never arrives ends with an error, counted "
      "from the last step that did", () {
    fakeAsync((async) {
      late final _SearchingRealm realm;
      unawaited(_SearchingRealm.open().then((opened) => realm = opened));
      async.flushMicrotasks();
      final tab = realm.openTab();
      async.flushMicrotasks();
      final almost = realmSearchSilenceLimit - const Duration(seconds: 1);

      async.elapse(almost);
      realm.send(realm.searches.single, 1, rows: ["alex"]);
      async.elapse(almost);
      expect(tab.isDone, isFalse);
      expect(tab.updates.last.status, _loading);

      async.elapse(const Duration(seconds: 1));

      expect(tab.updates.last.failure, contains("stopped answering"));
      expect(tab.isDone, isTrue);
      expect(realm.canceled, realm.searches);
      expect(realm.searches, hasLength(1));
      expect(async.pendingTimers, isEmpty);
    });
  });

  test("a realm that never answers ends the search instead of retrying "
      "forever", () {
    fakeAsync((async) {
      late final _SearchingRealm realm;
      unawaited(_SearchingRealm.open().then((opened) => realm = opened));
      async.flushMicrotasks();
      realm.nats.disconnect();
      final tab = realm.openTab();

      async.elapse(realmSearchSilenceLimit);

      expect(tab.updates.single.failure, contains("stopped answering"));
      expect(tab.isDone, isTrue);
    });
  });
}

const _loading = skir.RealmPresentationSearchStatus.loading;
const _ready = skir.RealmPresentationSearchStatus.ready;

final _scope = Provider<Ref>((ref) => ref);

final _realmId = skir.recordId("realm_instance:main");

final _request = skir.RealmPresentationSearchRequest(
  subscriptionId: "panel:search:test",
  generation: skir.CatalogGeneration(value: "catalog:test"),
  capabilityId: skir.CapabilityId(value: "test.search"),
  payload: skir.DataValue.unfilled,
  resultType: textTemplate,
  query: skir.RealmSearchQuery.defaultInstance,
  operationContext: null,
);

/// The Realm side of every search ada's panel starts, each at the address the
/// panel chose for it.
final class _SearchingRealm {
  _SearchingRealm._(this._world, {required bool answers}) {
    // The panel listens before it asks, which tells the address to answer.
    nats.admitSubscription = (subject, {required persistent}) {
      final search = subject.replaceFirst("service.from.", "service.to.");
      nats
        ..registerHandler(search, (_) {
          searches.add(subject);
          return answers
              ? _requestSerializer.toBytes(_snapshot(const [], _loading))
              : Completer<Uint8List>().future;
        })
        ..registerHandler("$search.cancel", (_) {
          canceled.add(subject);
          return skir.CancelRealmPresentationSearchResult.serializer.toBytes(
            skir.CancelRealmPresentationSearchResult.canceled,
          );
        });
      return null;
    };
  }

  static Future<_SearchingRealm> open({bool answers = true}) async =>
      _SearchingRealm._(
        await signedInWorld([signedIn(ada, organization: acme)]),
        answers: answers,
      );

  static final _requestSerializer =
      skir.RealmPresentationSearchUpdate.serializer;

  final World _world;

  /// The step address of every search started, oldest first.
  final searches = <String>[];

  /// The step address of every search cancelled, oldest first.
  final canceled = <String>[];

  FakeNats get nats => _world.nats;

  _Tab openTab() => _Tab(
    NatsRealmPresentationSearchTransport(
      ref: _world.container.read(_scope),
      userId: _world.container.read(userIdProvider).requireValue!,
      organizationId: acme.organizationId,
      realmId: _realmId,
    ).watch(_request),
  );

  /// Sends step [sequence] of [search], holding only the new [rows].
  void send(
    String search,
    int sequence, {
    List<String> rows = const [],
    skir.RealmPresentationSearchStatus status = _loading,
  }) => nats.connection.emitMessageOnSubject(
    search,
    skir.RealmPresentationSearchStep.serializer.toBytes(
      skir.RealmPresentationSearchStep(
        sequence: sequence,
        update: _snapshot(rows, status),
      ),
    ),
  );

  static skir.RealmPresentationSearchUpdate _snapshot(
    List<String> rows,
    skir.RealmPresentationSearchStatus status,
  ) => skir.RealmPresentationSearchUpdate.createSnapshot(
    subscriptionId: _request.subscriptionId,
    status: status,
    values: rows.map(skir.DataValue.wrapStringValue),
    guidance: const [],
    diagnostics: const [],
  );
}

/// One browser tab reading a search. Every tab sends the same request.
final class _Tab {
  _Tab(Stream<skir.RealmPresentationSearchUpdate> stream) {
    _reading = stream.listen(updates.add, onDone: () => isDone = true);
  }

  late final StreamSubscription<skir.RealmPresentationSearchUpdate> _reading;
  final updates = <skir.RealmPresentationSearchUpdate>[];
  bool isDone = false;

  List<String> get rows => updates.last.rows;

  Future<void> close() => _reading.cancel();
}

extension on skir.RealmPresentationSearchUpdate {
  List<String> get rows => switch (this) {
    skir.RealmPresentationSearchUpdate_snapshotWrapper(:final value) => [
      for (final row in value.values) ?row.authoredString,
    ],
    _ => const [],
  };

  skir.RealmPresentationSearchStatus? get status => switch (this) {
    skir.RealmPresentationSearchUpdate_snapshotWrapper(:final value) =>
      value.status,
    _ => null,
  };

  String? get failure => switch (this) {
    skir.RealmPresentationSearchUpdate_unavailableErrorWrapper(:final value) =>
      value.diagnostics.single.message,
    _ => null,
  };
}
