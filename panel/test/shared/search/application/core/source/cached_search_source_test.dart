// ignore_for_file: cascade_invocations

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("CachedSearchSource", () {
    test("memoizes ready snapshots by parsed query", () {
      final inner = FakeSearchSource();
      final source = inner.cached(capacity: 2);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final alpha = queryContext("alpha");
      final beta = queryContext("beta");

      source.search(alpha);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      source.search(beta);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("beta")]));
      source.search(alpha);

      expect(resultIds(snapshots.last), ["alpha"]);
      expect(inner.searches, [alpha, beta, alpha]);
    });

    test("memoizes the answer to the initial query", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);
      final initial = readySnapshot(nodes: [resultNode("initial")]);

      source.initialize(SearchQueryContext.empty);
      inner.emitSnapshot(initial);
      source.search(queryContext("beta"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("beta")]));
      source.search(SearchQueryContext.empty);

      expect(snapshots.last, initial);
    });

    test("the first fresh batch replaces retained results", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("alpha"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      source.search(queryContext("beta"));
      inner.emitSnapshot(SearchSourceSnapshot.loading());
      expect(resultIds(snapshots.last), ["alpha"]);

      final batch = SearchSourceSnapshot.loading(nodes: [resultNode("beta")]);
      inner.emitSnapshot(batch);

      expect(snapshots.last, batch);
    });

    test("keeps partial results when the same search then fails", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("alpha"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      source.search(queryContext("beta"));
      inner.emitSnapshot(
        SearchSourceSnapshot.loading(nodes: [resultNode("beta")]),
      );
      inner.emitSnapshot(errorSnapshot("Beta failed"));

      expect(
        snapshots.last,
        errorSnapshot("Beta failed", nodes: [resultNode("beta")]),
      );
    });

    test("does not carry errors of the previous query into the next", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("alpha"));
      inner.emitSnapshot(
        SearchSourceSnapshot.ready(
          nodes: [resultNode("alpha")],
          errorSummaries: const [
            SearchErrorSummary(
              id: "alpha",
              message: "Alpha was incomplete",
              severity: SearchErrorSeverity.warning,
            ),
          ],
        ),
      );
      source.search(queryContext("beta"));

      expect(resultIds(snapshots.last), ["alpha"]);
      expect(snapshots.last.errorSummaries, isEmpty);
    });

    test("retains the previous result while a new query starts", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("alpha"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));

      source.search(queryContext("beta"));

      expect(snapshots.last.status, SearchSourceStatus.loading);
      expect(resultIds(snapshots.last), ["alpha"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
      expect(inner.searches, [queryContext("alpha"), queryContext("beta")]);
    });

    test("evicts the least recently used parsed query", () {
      final inner = FakeSearchSource();
      final source = inner.cached(capacity: 1);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final alpha = queryContext("alpha");
      final beta = queryContext("beta");

      source.search(alpha);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      source.search(beta);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("beta")]));
      source.search(alpha);

      expect(snapshots.last.status, SearchSourceStatus.loading);
      expect(resultIds(snapshots.last), ["beta"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("can refresh without retaining stale results", () {
      final inner = FakeSearchSource();
      final source = inner.cached(retainStaleResults: false);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final context = queryContext("alpha");

      source.search(context);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(snapshots.last.status, SearchSourceStatus.loading);
      expect(snapshots.last.nodes, isEmpty);
    });

    test("caches successful preview results by resultId", () async {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      const request = SearchPreviewRequest(resultId: "alpha");

      final first = await source.preview(request);
      inner.previewResult = const SearchPreviewRequestResult.data(
        data: "changed",
      );
      final second = await source.preview(request);

      expect(first, const SearchPreviewRequestResult.data(data: "preview"));
      expect(second, const SearchPreviewRequestResult.data(data: "preview"));
      expect(inner.previewRequests, [request]);
    });

    test("forgets the previews of results that lost access", () async {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      const secret = SearchPreviewRequest(resultId: "secret");
      const public = SearchPreviewRequest(resultId: "public");
      source.initialize(SearchQueryContext.empty);
      inner.emitSnapshot(
        readySnapshot(nodes: [resultNode("secret"), resultNode("public")]),
      );
      await source.preview(secret);
      await source.preview(public);

      inner
        ..emitSnapshot(
          lostAccessSnapshot({"secret"}, nodes: [resultNode("public")]),
        )
        ..previewResult = const SearchPreviewRequestResult.error(
          message: "refused",
        );

      expect(
        await source.preview(secret),
        const SearchPreviewRequestResult.error(message: "refused"),
      );
      expect(
        await source.preview(public),
        const SearchPreviewRequestResult.data(data: "preview"),
      );
    });

    test("a preview on its way cannot return after access was lost", () async {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      const secret = SearchPreviewRequest(resultId: "secret");
      const public = SearchPreviewRequest(resultId: "public");
      source.initialize(SearchQueryContext.empty);
      final found = readySnapshot(
        nodes: [resultNode("secret"), resultNode("public")],
      );
      inner.emitSnapshot(found);
      final lateSecret = Completer<SearchPreviewRequestResult>();
      final latePublic = Completer<SearchPreviewRequestResult>();
      inner.pendingPreview = lateSecret.future;
      final refused = source.preview(secret);
      inner.pendingPreview = latePublic.future;
      final allowed = source.preview(public);

      inner.emitSnapshot(
        lostAccessSnapshot({"secret"}, nodes: [resultNode("public")]),
      );
      expect(await refused, isA<SearchPreviewRequestResultError>());

      // Access returns before the old answer arrives.
      source.search(SearchQueryContext.empty);
      inner.emitSnapshot(found);
      lateSecret.complete(const SearchPreviewRequestResult.data(data: "old"));
      latePublic.complete(
        const SearchPreviewRequestResult.data(data: "public"),
      );
      await pumpEventQueue();
      inner.pendingPreview = null;

      expect(
        await allowed,
        const SearchPreviewRequestResult.data(data: "public"),
      );
      expect(
        await source.preview(public),
        const SearchPreviewRequestResult.data(data: "public"),
      );
      expect(
        await source.preview(secret),
        const SearchPreviewRequestResult.data(data: "preview"),
      );
    });

    test("a preview answered as access is lost is refused", () async {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      source.initialize(SearchQueryContext.empty);
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("secret")]));
      final answer = Completer<SearchPreviewRequestResult>();
      inner.pendingPreview = answer.future;
      final preview = source.preview(
        const SearchPreviewRequest(resultId: "secret"),
      );

      answer.complete(const SearchPreviewRequestResult.data(data: "secret"));
      inner.emitSnapshot(lostAccessSnapshot({"secret"}));

      expect(await preview, isA<SearchPreviewRequestResultError>());
    });

    test("a replayed answer does not report lost access again", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);
      source.initialize(queryContext("alpha"));
      // One source lost access while another answered.
      inner.emitSnapshot(
        lostAccessSnapshot(
          {"secret"},
          nodes: [resultNode("public")],
        ).copyWith(status: SearchSourceStatus.ready),
      );
      expect(snapshots.last.accessLosses, hasLength(1));
      source.search(queryContext("beta"));

      source.search(queryContext("alpha"));

      expect(resultIds(snapshots.last), ["public"]);
      expect(snapshots.last.accessLosses, isEmpty);
    });

    test("does not cache preview errors", () async {
      final inner = FakeSearchSource()
        ..previewResult = const SearchPreviewRequestResult.error(
          message: "boom",
        );
      final source = inner.cached();
      addTearDown(source.dispose);
      const request = SearchPreviewRequest(resultId: "alpha");

      final first = await source.preview(request);
      final second = await source.preview(request);

      expect(first, const SearchPreviewRequestResult.error(message: "boom"));
      expect(second, const SearchPreviewRequestResult.error(message: "boom"));
      expect(inner.previewRequests, [request, request]);
    });

    test("preview cache key uses resultId only", () async {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final firstRequest = SearchPreviewRequest(
        resultId: "alpha",
        queryContext: queryContext("first"),
      );
      final secondRequest = SearchPreviewRequest(
        resultId: "alpha",
        queryContext: queryContext("second"),
      );

      await source.preview(firstRequest);
      final second = await source.preview(secondRequest);

      expect(second, const SearchPreviewRequestResult.data(data: "preview"));
      expect(inner.previewRequests, [firstRequest]);
    });

    test("loading before any ready snapshot passes through unchanged", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final loading = SearchSourceSnapshot.loading(
        guidance: const [SearchGuidance(id: "loading", title: "Loading")],
      );

      inner.emitSnapshot(loading);

      expect(snapshots, [loading]);
    });

    test("error before any ready snapshot passes through unchanged", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final error = errorSnapshot("Network failed");

      inner.emitSnapshot(error);

      expect(snapshots, [error]);
    });

    test("idle before any ready snapshot passes through unchanged", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final idle = SearchSourceSnapshot.idle(
        guidance: const [SearchGuidance(id: "empty", title: "Start typing")],
      );

      inner.emitSnapshot(idle);

      expect(snapshots, [idle]);
    });

    test("ready snapshot passes through and becomes cache", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);

      inner.emitSnapshot(ready);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(snapshots.first, ready);
      expect(resultIds(snapshots.last), ["alpha"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("second ready snapshot replaces previous cache", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final first = readySnapshot(nodes: [resultNode("alpha")]);
      final second = readySnapshot(nodes: [resultNode("beta")]);

      inner.emitSnapshot(first);
      inner.emitSnapshot(second);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(resultIds(snapshots.last), ["beta"]);
    });

    test("partial results are not retained for the next query", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);
      final loadingWithDifferentNode = SearchSourceSnapshot.loading(
        nodes: [resultNode("beta")],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(loadingWithDifferentNode);
      source.search(queryContext("next"));
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(resultIds(snapshots.last), ["alpha"]);
    });

    test("results of a failed search are not retained for the next query", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);
      final errorWithDifferentNode = errorSnapshot(
        "Network failed",
        nodes: [resultNode("beta")],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(errorWithDifferentNode);
      source.search(queryContext("next"));
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(resultIds(snapshots.last), ["alpha"]);
    });

    test("idle does not replace cache", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);
      final idleWithDifferentNode = SearchSourceSnapshot.idle(
        nodes: [resultNode("beta")],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(idleWithDifferentNode);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(resultIds(snapshots.last), ["alpha"]);
    });

    test("loading after ready emits loading with cached stale nodes", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);

      inner.emitSnapshot(ready);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(snapshots.last.status, SearchSourceStatus.loading);
      expect(resultIds(snapshots.last), ["alpha"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("error after ready emits error with cached stale nodes", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(nodes: [resultNode("alpha")]);
      final error = errorSnapshot("Network failed");

      inner.emitSnapshot(ready);
      inner.emitSnapshot(error);

      expect(snapshots.last.status, SearchSourceStatus.error);
      expect(resultIds(snapshots.last), ["alpha"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
      expect(snapshots.last.errorSummaries, error.errorSummaries);
    });

    test("stale marking is recursive through sections", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(
        nodes: [
          sectionNode("section", [
            sectionNode("nested", [resultNode("alpha")]),
          ]),
        ],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("section nodes are preserved while child results become stale", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = readySnapshot(
        nodes: [
          sectionNode("section", [resultNode("alpha")]),
        ],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      final section = snapshots.last.nodes.single as SearchSectionNode;
      expect(section.id, "section");
      expect(section.title, "section");
      expect(resultIds(snapshots.last), ["alpha"]);
      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("already stale result stays stale", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      final ready = SearchSourceSnapshot.ready(
        nodes: [
          SearchNode.result(
            result: searchResult("alpha").copyWith(isStale: true),
          ),
        ],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(SearchSourceSnapshot.loading());

      expect(
        resultsOf(snapshots.last).map((result) => result.isStale).toList(),
        [true],
      );
    });

    test("loading uses current guidance with cached nodes", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      const cachedGuidance = SearchGuidance(id: "ready", title: "Ready");
      const loadingGuidance = SearchGuidance(id: "loading", title: "Loading");
      final ready = SearchSourceSnapshot.ready(
        nodes: [resultNode("alpha")],
        guidance: const [cachedGuidance],
      );
      final loading = SearchSourceSnapshot.loading(
        guidance: const [loadingGuidance],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(loading);

      expect(snapshots.last.guidance, const [loadingGuidance]);
      expect(resultIds(snapshots.last), ["alpha"]);
    });

    test("error preserves current error guidance", () {
      final inner = FakeSearchSource();
      final source = inner.cached();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      const errorGuidance = SearchGuidance(id: "retry", title: "Try again");
      final ready = readySnapshot(nodes: [resultNode("alpha")]);
      final error = errorSnapshot(
        "Network failed",
        guidance: const [errorGuidance],
      );

      inner.emitSnapshot(ready);
      inner.emitSnapshot(error);

      expect(snapshots.last.guidance, const [errorGuidance]);
    });
  });
}
