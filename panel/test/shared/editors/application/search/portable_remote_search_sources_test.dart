import "package:fake_async/fake_async.dart";
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("a realm search", () {
    test("releases its watch when retired before the first update", () async {
      final realm = _Realm();
      final _BoundSource(:source, :snapshots) = realm.bound();
      source.initialize(queryContext("first"));
      await pumpEventQueue();
      expect(realm.watches.single.open, isTrue);

      source.cancelSearch();

      expect(realm.watches.single.open, isFalse);
      realm.watches.single.publish(ready: true, rows: ["late"]);
      await pumpEventQueue();
      expect(snapshots, [SearchSourceSnapshot.loading()]);
    });

    test("starts again after it was retired", () async {
      final realm = _Realm();
      final _BoundSource(:source, :snapshots) = realm.bound();
      source.initialize(queryContext("first"));
      await pumpEventQueue();
      source
        ..cancelSearch()
        ..search(queryContext("second"));
      await pumpEventQueue();
      realm.watches.last.publish(ready: true, rows: ["fresh"]);
      await pumpEventQueue();

      expect(realm.queries, ["first", "second"]);
      expect(snapshots.last.status, SearchSourceStatus.ready);
      expect(_titles(snapshots.last), ["fresh"]);
    });

    for (final (name, onCancel) in <(String, Future<void> Function())>[
      ("never finishes", () => Completer<void>().future),
      ("fails", () => Future.error(StateError("The realm did not cancel"))),
    ]) {
      test("is replaced at once when releasing it $name", () async {
        final realm = _Realm(onCancel: onCancel);
        final _BoundSource(:source, :snapshots) = realm.bound();
        source.initialize(queryContext("first"));
        await pumpEventQueue();
        final retired = realm.watches.single;

        source.search(queryContext("second"));
        await pumpEventQueue();
        expect(realm.queries, ["first", "second"]);

        retired
          ..publish(rows: ["old"])
          ..fail(StateError("late"));
        realm.watches.last.publish(ready: true, rows: ["fresh"]);
        await pumpEventQueue();

        expect(snapshots.expand(_titles), ["fresh"]);
        expect(snapshots.expand((item) => item.errorSummaries), isEmpty);
      });

      test("still finishes when releasing it $name", () async {
        final realm = _Realm(onCancel: onCancel);
        final _BoundSource(:source, :snapshots) = realm.bound();
        source.initialize(queryContext("first"));
        await pumpEventQueue();

        realm.watches.single.publish(ready: true, rows: ["fresh"]);
        await pumpEventQueue();

        expect(realm.watches.single.open, isFalse);
        expect(snapshots.last.status, SearchSourceStatus.ready);
        expect(_titles(snapshots.last), ["fresh"]);
        source.dispose();
        await pumpEventQueue();
      });
    }

    for (final (name, fail) in <(String, void Function(_Watch))>[
      ("the search fails", (watch) => watch.publishFailure()),
      ("the realm fails", (watch) => watch.publishInternalError()),
      ("the provider fails", (watch) => watch.publishUnavailable()),
      ("the saved resources changed", (watch) => watch.publishStale()),
      ("the connection drops", (watch) => watch.fail(_lost)),
      ("the updates end early", (watch) => watch.end()),
    ]) {
      test("keeps the rows it found when $name", () async {
        final realm = _Realm();
        final _BoundSource(:source, :snapshots) = realm.bound();
        source.initialize(queryContext("first"));
        await pumpEventQueue();
        final watch = realm.watches.single..publish(rows: ["found"]);
        await pumpEventQueue();

        fail(watch);
        await pumpEventQueue();

        expect(snapshots.last.status, SearchSourceStatus.error);
        expect(_titles(snapshots.last), ["found"]);
        expect(watch.open, isFalse);
      });
    }

    for (final kind in [
      NatsFailureKind.permission,
      NatsFailureKind.authentication,
    ]) {
      test("clears its rows when access is lost to ${kind.name}", () async {
        final realm = _Realm();
        final _BoundSource(:source, :snapshots) = realm.bound();
        source.initialize(queryContext("first"));
        await pumpEventQueue();
        realm.watches.single.publish(rows: ["secret"]);
        await pumpEventQueue();
        expect(_titles(snapshots.last), ["secret"]);

        realm.watches.single.fail(_refused(kind));
        await pumpEventQueue();

        expect(snapshots.last.status, SearchSourceStatus.error);
        expect(snapshots.last.nodes, isEmpty);
      });
    }

    test("does not carry rows into the failure of the next search", () async {
      final realm = _Realm();
      final _BoundSource(:source, :snapshots) = realm.bound();
      source.initialize(queryContext("first"));
      await pumpEventQueue();
      realm.watches.single.publish(rows: ["first"]);
      await pumpEventQueue();

      source.search(queryContext("second"));
      await pumpEventQueue();
      realm.watches.last.publishFailure();
      await pumpEventQueue();

      expect(snapshots.last.status, SearchSourceStatus.error);
      expect(snapshots.last.nodes, isEmpty);
    });

    test("reports a watch that cannot start and can search again", () async {
      final realm = _Realm()..startFailure = StateError("no connection");
      final _BoundSource(:source, :snapshots) = realm.bound();

      source.initialize(queryContext("first"));
      await pumpEventQueue();
      expect(snapshots.last.status, SearchSourceStatus.error);
      expect(
        snapshots.last.errorSummaries.single.message,
        contains("no connection"),
      );

      realm.startFailure = null;
      source.search(queryContext("second"));
      await pumpEventQueue();
      realm.watches.single.publish(ready: true, rows: ["fresh"]);
      await pumpEventQueue();
      expect(_titles(snapshots.last), ["fresh"]);
    });

    test("opens no watch when retired as it starts", () async {
      final realm = _Realm();
      final _BoundSource(:source) = realm.bound();
      source.snapshots.listen((_) => source.cancelSearch());

      source.initialize(queryContext("first"));
      await pumpEventQueue();

      expect(realm.watches, isEmpty);
    });
  });

  group("losing access to a realm search", () {
    for (final (name, lose) in <(String, void Function(_Watch))>[
      (
        "permission",
        (watch) => watch.fail(_refused(NatsFailureKind.permission)),
      ),
      (
        "authentication",
        (watch) => watch.fail(_refused(NatsFailureKind.authentication)),
      ),
      (
        "a missing sign in",
        (watch) => watch.fail(ApiException.notAuthenticated()),
      ),
      ("a provider that denies permission", (watch) => watch.publishDenied()),
    ]) {
      test("clears cached and found rows on $name", () async {
        final realm = _Realm(wrap: _cached);
        final _BoundSource(:source, :snapshots) = realm.bound();
        await realm.answer(source, "first", ["secret"]);
        source.search(queryContext("second"));
        await pumpEventQueue();
        expect(_titles(snapshots.last), ["secret"]);
        realm.watches.last.publish(rows: ["partial"]);
        await pumpEventQueue();
        expect(_titles(snapshots.last), ["partial"]);

        lose(realm.watches.last);
        await pumpEventQueue();

        expect(snapshots.last.status, SearchSourceStatus.error);
        expect(snapshots.last.nodes, isEmpty);

        snapshots.clear();
        source
          ..search(queryContext("first"))
          ..search(queryContext("third"));
        await pumpEventQueue();
        expect(snapshots.expand(_titles), isEmpty);
      });
    }

    test("keeps cached rows when the realm only fails", () async {
      final realm = _Realm(wrap: _cached);
      final _BoundSource(:source, :snapshots) = realm.bound();
      await realm.answer(source, "first", ["known"]);
      source.search(queryContext("second"));
      await pumpEventQueue();

      realm.watches.last.fail(_lost);
      await pumpEventQueue();
      expect(snapshots.last.status, SearchSourceStatus.error);
      expect(_titles(snapshots.last), ["known"]);

      source.search(queryContext("first"));
      expect(_titles(snapshots.last), ["known"]);
    });

    test("keeps cached rows of the other sources", () async {
      final realm = _Realm(
        wrap: (leaf) => _cached(
          _debounced(
            skir.SearchProvider.createMerge(
              children: [
                leaf,
                staticSearchProvider(["public"]),
              ],
            ),
          ),
        ),
      );
      final _BoundSource(:source, :snapshots) = realm.bound();
      source.initialize(queryContext("first"));
      await pumpEventQueue();
      realm.watches.last.publish(ready: true, rows: ["secret"]);
      await pumpEventQueue();
      expect(_titles(snapshots.last), ["secret", "public"]);

      source.search(queryContext("second"));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      realm.watches.last.fail(_refused(NatsFailureKind.permission));
      await pumpEventQueue();
      expect(_titles(snapshots.last), ["public"]);

      snapshots.clear();
      // The delay keeps the children quiet, so this is what the cache holds.
      source.search(queryContext("first"));
      expect(snapshots.map(_titles), [
        ["public"],
      ]);
    });

    test("removes its recent choices and keeps the others", () async {
      final storage = MemorySearchHistory();
      skir.SearchProvider wrap(skir.SearchProvider leaf) =>
          skir.SearchProvider.createHistory(
            historyKey: "recent",
            label: textLiteral("Recent"),
            capacity: 5,
            child: skir.SearchProvider.createMerge(
              children: [
                _cached(leaf),
                staticSearchProvider(["public"]),
              ],
            ),
          );
      final realm = _Realm(wrap: wrap, historyStorage: storage);
      final _BoundSource(:source, :snapshots) = realm.bound();
      await realm.answer(source, "", ["secret"]);
      for (final result in resultsOf(snapshots.last)) {
        await realm.binding.choose(result);
      }
      await pumpEventQueue();
      expect(_storedTitles(storage), ["public", "secret"]);

      source.search(SearchQueryContext.empty);
      await pumpEventQueue();
      realm.watches.last.fail(_refused(NatsFailureKind.permission));
      await pumpEventQueue();

      expect(_titles(snapshots.last), ["public", "public"]);
      expect(_storedTitles(storage), ["public"]);

      final reopened = _Realm(wrap: wrap, historyStorage: storage);
      final later = reopened.bound();
      later.source.initialize(SearchQueryContext.empty);
      await pumpEventQueue();
      expect(later.snapshots.expand(_titles), isNot(contains("secret")));
    });

    test("removes recent choices that load after it", () async {
      final stored = MemorySearchHistory();
      final realm = _Realm(wrap: _history, historyStorage: stored);
      final _BoundSource(:source, :snapshots) = realm.bound();
      await realm.answer(source, "", ["secret"]);
      await realm.binding.choose(resultsOf(snapshots.last).single);
      await pumpEventQueue();
      expect(_storedTitles(stored), ["secret"]);

      final load = Completer<List<SearchResult>>();
      final slow = MemorySearchHistory(pendingLoad: load.future);
      final reopened = _Realm(wrap: _history, historyStorage: slow);
      final later = reopened.bound();
      later.source.initialize(SearchQueryContext.empty);
      await pumpEventQueue();
      reopened.watches.last.fail(_refused(NatsFailureKind.permission));
      await pumpEventQueue();

      load.complete(stored.results);
      await pumpEventQueue();

      expect(later.snapshots.expand(_titles), isEmpty);
      expect(slow.writes, 1);
      expect(slow.results, isEmpty);
    });

    test("can show and remember rows once access returns", () async {
      final storage = MemorySearchHistory();
      final realm = _Realm(
        wrap: (leaf) => _history(_cached(leaf)),
        historyStorage: storage,
      );
      final _BoundSource(:source, :snapshots) = realm.bound();
      source.initialize(SearchQueryContext.empty);
      await pumpEventQueue();
      realm.watches.last.fail(_refused(NatsFailureKind.permission));
      await pumpEventQueue();

      source.search(SearchQueryContext.empty);
      await pumpEventQueue();
      realm.watches.last.publish(ready: true, rows: ["granted"]);
      await pumpEventQueue();
      await realm.binding.choose(resultsOf(snapshots.last).single);
      await pumpEventQueue();
      source.search(SearchQueryContext.empty);
      await pumpEventQueue();

      expect(_titles(snapshots.last), ["granted", "granted"]);
      expect(_storedTitles(storage), ["granted"]);
    });
  });

  group("an HTTP search", () {
    test("aborts its request when retired before the answer", () async {
      final client = _HeldClient();
      final _BoundSource(:source, :snapshots) = _httpSearch(client);
      source.initialize(queryContext("first"));
      await pumpEventQueue();
      expect(client.requests.single.aborted, isFalse);

      source.cancelSearch();
      await pumpEventQueue();
      expect(client.requests.single.aborted, isTrue);

      client.requests.single.answer(["late"]);
      await pumpEventQueue();
      expect(snapshots, [SearchSourceSnapshot.loading()]);
      expect(client.closed, isFalse);
    });

    test("aborts the previous request and shows only the next", () async {
      final client = _HeldClient();
      final _BoundSource(:source, :snapshots) = _httpSearch(client);
      source.initialize(queryContext("first"));
      await pumpEventQueue();

      source.search(queryContext("second"));
      await pumpEventQueue();
      expect(client.requests, hasLength(2));
      expect(client.requests.first.aborted, isTrue);
      expect(client.requests.last.aborted, isFalse);

      client.requests.first.fail(RequestAbortedException());
      client.requests.last.answer(["fresh"]);
      await pumpEventQueue();

      expect(snapshots.expand(_titles), ["fresh"]);
      expect(snapshots.expand((item) => item.errorSummaries), isEmpty);
    });

    test(
      "aborts its request on disposal and keeps the shared client",
      () async {
        final client = _HeldClient();
        final _BoundSource(:source) = _httpSearch(client);
        source.initialize(queryContext("first"));
        await pumpEventQueue();

        source.dispose();
        await pumpEventQueue();

        expect(client.requests.single.aborted, isTrue);
        expect(client.closed, isFalse);
      },
    );

    test("aborts an answer whose body stalls past the timeout", () {
      fakeAsync((async) {
        final client = _HeldClient();
        final _BoundSource(:source, :snapshots) = _httpSearch(client);
        source.initialize(queryContext("first"));
        async.flushMicrotasks();
        client.requests.single.answerWithoutBody();

        async.elapse(const Duration(milliseconds: 1000));

        expect(snapshots.last.status, SearchSourceStatus.error);
        expect(
          snapshots.last.errorSummaries.single.message,
          "Search request timed out",
        );
        expect(client.requests.single.aborted, isTrue);
      });
    });

    test("leaves no timeout running once retired", () {
      fakeAsync((async) {
        final client = _HeldClient();
        final _BoundSource(:source) = _httpSearch(client);
        source.initialize(queryContext("first"));
        async.flushMicrotasks();

        source.cancelSearch();
        async.flushMicrotasks();

        expect(async.pendingTimers, isEmpty);
      });
    });

    for (final (status, kept) in [
      (401, <String>[]),
      (403, <String>[]),
      (429, ["known"]),
      (500, ["known"]),
    ]) {
      final effect = kept.isEmpty ? "forgets" : "keeps";
      test("$effect its cached rows on status $status", () async {
        final client = _HeldClient();
        final _BoundSource(:source, :snapshots) = _httpSearch(
          client,
          wrap: _cached,
        );
        source.initialize(queryContext("first"));
        await pumpEventQueue();
        client.requests.single.answer(["known"]);
        await pumpEventQueue();
        source.search(queryContext("second"));
        await pumpEventQueue();
        expect(_titles(snapshots.last), ["known"]);

        client.requests.last.refuse(status);
        await pumpEventQueue();
        expect(snapshots.last.status, SearchSourceStatus.error);
        expect(_titles(snapshots.last), kept);

        source.search(queryContext("first"));
        expect(_titles(snapshots.last), kept);
      });
    }
  });
}

const _lost = NatsClientException(
  kind: NatsFailureKind.unavailable,
  message: "The test took the realm away",
);

NatsClientException _refused(NatsFailureKind kind) =>
    NatsClientException(kind: kind, message: "refused");

skir.SearchProvider _cached(skir.SearchProvider child) =>
    skir.SearchProvider.createCache(
      capacity: 10,
      retainStaleResults: true,
      child: child,
    );

skir.SearchProvider _debounced(skir.SearchProvider child) =>
    skir.SearchProvider.createDebounce(durationMilliseconds: 1, child: child);

skir.SearchProvider _history(skir.SearchProvider child) =>
    skir.SearchProvider.createHistory(
      historyKey: "recent",
      label: textLiteral("Recent"),
      capacity: 5,
      child: child,
    );

List<String?> _storedTitles(MemorySearchHistory storage) =>
    storage.results.map((result) => result.title).toList();

final _capability = skir.CapabilityId(value: "test.search");

final _row = inputExpression(SearchControlScenario.rowBinding);

final _mapping = skir.SearchResultMapping(
  rowBinding: declareBinding(SearchControlScenario.rowBinding, textTemplate),
  keyBinding: declareBinding(SearchControlScenario.keyBinding, textTemplate),
  selectedValue: _row,
  presentation: skir.PresentationNode.defaultInstance,
  label: _row,
);

List<String?> _titles(SearchSourceSnapshot snapshot) =>
    resultsOf(snapshot).map((result) => result.title).toList();

/// The source of a binding with everything it emits, disposed with the test.
final class _BoundSource {
  _BoundSource(PortableSearchBinding binding) : source = binding.source {
    source.snapshots.listen(snapshots.add);
    addTearDown(source.dispose);
    addTearDown(binding.dispose);
  }

  final SearchSource source;
  final snapshots = <SearchSourceSnapshot>[];
}

_BoundSource _httpSearch(
  Client client, {
  skir.SearchProvider Function(skir.SearchProvider leaf)? wrap,
}) => _BoundSource(
  SearchControlScenario(
    provider: (wrap ?? (leaf) => leaf)(
      skir.SearchProvider.createHttpJson(
        uri: textLiteral("https://example.test/search"),
        parameters: const [],
        resultPath: r"$[*]",
        resultType: textTemplate,
        key: _row,
        result: _mapping,
        contextBindings: const [],
        selectors: const [],
        timeoutMilliseconds: 1000,
      ),
    ),
  ).bind(http: client),
);

/// A realm whose search watches the test answers. Releasing a watch ends as
/// [onCancel] does. [wrap] composes the realm provider with others, whose
/// history [historyStorage] keeps.
final class _Realm {
  _Realm({this.onCancel, this.wrap, this.historyStorage});

  final skir.SearchProvider Function(skir.SearchProvider leaf)? wrap;
  final SearchHistoryStorage? historyStorage;
  final Future<void> Function()? onCancel;
  final watches = <_Watch>[];
  final queries = <String>[];

  /// What opening a watch throws; null lets it open.
  Error? startFailure;

  _BoundSource bound() => _BoundSource(binding);

  /// Starts [source] with [query] and answers it with [rows].
  Future<void> answer(
    SearchSource source,
    String query,
    List<String> rows,
  ) async {
    source.initialize(queryContext(query));
    await pumpEventQueue();
    watches.last.publish(ready: true, rows: rows);
    await pumpEventQueue();
  }

  late final PortableSearchBinding binding = SearchControlScenario(
    multiple: true,
    historyStorage: historyStorage,
    capabilities: [
      skir.CapabilityDefinition.createSearch(
        capabilityId: _capability,
        requestType: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
        resultType: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
      ),
    ],
    provider: (wrap ?? (leaf) => leaf)(
      skir.SearchProvider.createRealmCallback(
        capabilityId: _capability,
        payload: textLiteral(""),
        key: _row,
        result: _mapping,
        selectors: const [],
      ),
    ),
  ).bind(watchRealm: _watch);

  Stream<skir.RealmPresentationSearchUpdate> _watch(
    skir.RealmPresentationSearchRequest request,
  ) {
    if (startFailure case final failure?) throw failure;
    queries.add(request.query.normalizedQuery);
    final watch = _Watch(request.subscriptionId, onCancel);
    watches.add(watch);
    return watch.updates;
  }
}

/// One watch the panel opened, which keeps answering after its release the
/// way updates already on their way do.
final class _Watch {
  _Watch(this._id, Future<void> Function()? onCancel) {
    _controller = StreamController(
      onCancel: () {
        open = false;
        return onCancel?.call();
      },
    );
    updates = _controller.stream;
  }

  final String _id;
  late final StreamController<skir.RealmPresentationSearchUpdate> _controller;
  late final Stream<skir.RealmPresentationSearchUpdate> updates;
  bool open = true;

  void _add(skir.RealmPresentationSearchUpdate update) =>
      _controller.add(update);

  void _snapshot(
    skir.RealmPresentationSearchStatus status, [
    List<String> rows = const [],
  ]) => _add(
    skir.RealmPresentationSearchUpdate.createSnapshot(
      subscriptionId: _id,
      status: status,
      values: rows.map(skir.DataValue.wrapStringValue),
      guidance: const [],
      diagnostics: const [],
    ),
  );

  void publish({List<String> rows = const [], bool ready = false}) => _snapshot(
    ready
        ? skir.RealmPresentationSearchStatus.ready
        : skir.RealmPresentationSearchStatus.loading,
    rows,
  );

  void publishFailure() =>
      _snapshot(skir.RealmPresentationSearchStatus.searchFailedError);

  void publishInternalError() =>
      _add(skir.RealmPresentationSearchUpdate.createInternalError());

  void publishUnavailable() => _add(
    skir.RealmPresentationSearchUpdate.createUnavailableError(
      subscriptionId: _id,
      diagnostics: const [],
    ),
  );

  void publishDenied() => _add(
    skir.RealmPresentationSearchUpdate.createPermissionDeniedError(
      subscriptionId: _id,
      diagnostics: const [],
    ),
  );

  void publishStale() => _add(
    skir.RealmPresentationSearchUpdate.createStaleObservationError(
      subscriptionId: _id,
      observation: skir.StaleAuthoringObservation.defaultInstance,
    ),
  );

  void fail(Object error) => _controller.addError(error);

  void end() => unawaited(_controller.close());
}

/// A client that holds every request until the test answers it. Like a client
/// without abort support, it only records that a request was aborted.
final class _HeldClient extends BaseClient {
  final requests = <_HeldRequest>[];
  bool closed = false;

  @override
  Future<StreamedResponse> send(BaseRequest request) {
    final held = _HeldRequest(request);
    requests.add(held);
    return held._response.future;
  }

  @override
  void close() => closed = true;
}

final class _HeldRequest {
  _HeldRequest(this._request) {
    if (_request case Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.whenComplete(() => aborted = true));
    }
  }

  final BaseRequest _request;
  final _response = Completer<StreamedResponse>();
  bool aborted = false;

  void answer(List<String> rows) => _response.complete(
    StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(rows))),
      200,
      request: _request,
    ),
  );

  void refuse(int status) => _response.complete(
    StreamedResponse(const Stream.empty(), status, request: _request),
  );

  void answerWithoutBody() => _response.complete(
    StreamedResponse(
      StreamController<List<int>>().stream,
      200,
      request: _request,
    ),
  );

  void fail(Object error) => _response.completeError(error);
}
