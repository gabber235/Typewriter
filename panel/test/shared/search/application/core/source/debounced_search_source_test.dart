// ignore_for_file: cascade_invocations

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("DebouncedSearchSource", () {
    testWidgets("cancels pending search on dispose", (tester) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));

      source.search(queryContext("alpha"));
      source.dispose();
      await tester.pump(const Duration(milliseconds: 100));

      expect(inner.searches, isEmpty);
    });

    testWidgets("forwards search after duration", (tester) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final context = queryContext("alpha");

      source.search(context);
      await tester.pump(const Duration(milliseconds: 99));
      expect(inner.searches, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));

      expect(inner.searches, [context]);
    });

    testWidgets("coalesces multiple searches into the latest context", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final first = queryContext("alpha");
      final second = queryContext("beta");
      final third = queryContext("gamma");

      source.search(first);
      await tester.pump(const Duration(milliseconds: 40));
      source.search(second);
      await tester.pump(const Duration(milliseconds: 40));
      source.search(third);
      await tester.pump(const Duration(milliseconds: 100));

      expect(inner.searches, [third]);
    });

    testWidgets("starts a new debounce window after previous search fired", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final first = queryContext("alpha");
      final second = queryContext("beta");

      source.search(first);
      await tester.pump(const Duration(milliseconds: 100));
      source.search(second);
      await tester.pump(const Duration(milliseconds: 99));
      expect(inner.searches, [first]);
      await tester.pump(const Duration(milliseconds: 1));

      expect(inner.searches, [first, second]);
    });

    testWidgets("allows the same context after debounce window", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final context = queryContext("alpha");

      source.search(context);
      await tester.pump(const Duration(milliseconds: 100));
      source.search(context);
      await tester.pump(const Duration(milliseconds: 100));

      expect(inner.searches, [context, context]);
    });

    testWidgets("ignores the previous search while a newer one waits", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("alpha"));
      await tester.pump(const Duration(milliseconds: 100));
      source.search(queryContext("beta"));
      inner.emitSnapshot(
        SearchSourceSnapshot.loading(nodes: [resultNode("alpha")]),
      );
      inner.emitSnapshot(errorSnapshot("Alpha failed"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
      expect(snapshots, isEmpty);

      await tester.pump(const Duration(milliseconds: 100));
      final beta = readySnapshot(nodes: [resultNode("beta")]);
      inner.emitSnapshot(beta);

      expect(snapshots, [beta]);
    });

    testWidgets("stops the previous search before waiting for the next", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner
          .debounced(const Duration(milliseconds: 50))
          .debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      final beta = queryContext("beta");

      source.search(queryContext("alpha"));
      await tester.pump(const Duration(milliseconds: 100));
      source.search(beta);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 50));

      expect(inner.searches, [beta]);
    });

    testWidgets("debounces preview and resolves after duration", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      const request = SearchPreviewRequest(resultId: "alpha");

      final future = source.preview(request);
      await tester.pump(const Duration(milliseconds: 99));
      expect(inner.previewRequests, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));

      final result = await future;
      expect(result, inner.previewResult);
      expect(inner.previewRequests, [request]);
    });

    testWidgets("superseded preview completes previous future with error", (
      tester,
    ) async {
      final inner = FakeSearchSource();
      final source = inner.debounced(const Duration(milliseconds: 100));
      addTearDown(source.dispose);
      const first = SearchPreviewRequest(resultId: "alpha");
      const second = SearchPreviewRequest(resultId: "beta");

      final firstFuture = source.preview(first);
      await tester.pump(const Duration(milliseconds: 40));
      final secondFuture = source.preview(second);
      final firstResult = await firstFuture;

      expect(
        firstResult,
        const SearchPreviewRequestResult.error(
          message: "Preview request superseded by a newer request",
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      final secondResult = await secondFuture;
      expect(secondResult, inner.previewResult);
      expect(inner.previewRequests, [second]);
    });
  });
}
