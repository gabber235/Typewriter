import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const selectors = [KeyValueSelectorDefinition(id: "tag", key: "#")];

  group("SearchController", () {
    test("projects scope changes without rerunning the source", () {
      final source = FakeSearchSource();
      final visible = ValueNotifier(false);
      final controller = SearchController(
        session: searchSession(source, scope: _VisibleWhile(visible)),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      addTearDown(visible.dispose);
      source.emitSnapshot(readySnapshot(nodes: [resultNode("a")]));

      expect(controller.snapshot.nodes, isEmpty);
      visible.value = true;

      expect(controller.snapshot.nodes.findResults({"a"}), hasLength(1));
      expect(source.searches, isEmpty);
    });

    test("does not start its source when its setup is invalid", () {
      final source = FakeSearchSource();
      final executor = SearchHostEffectExecutor<NamedHostEffect>((_) {});

      expect(
        () => SearchController(
          session: searchSession(source),
          baseSelectors: const [],
          hostEffectExecutors: [executor, executor],
        ),
        throwsArgumentError,
      );

      expect(source.initializeCount, 0);
    });

    test("command applicability reacts without recreating source", () {
      final source = FakeSearchSource();
      final enabled = ValueNotifier(false);
      final command = SearchCommand.single<String>(
        id: const SearchCommandId("test.open"),
        presentation: const SearchCommandPresentation(label: "Open"),
        matcher: const SearchResultMatcher(testResultType),
        dependencies: [enabled],
        evaluate: (value, target) => enabled.value
            ? const SearchCommandState.enabled()
            : const SearchCommandState.hidden(),
        execute: (context, value, target) async =>
            const SearchCommandResult.completed(),
      );
      final controller = SearchController(
        session: searchSession(source, commands: [command]),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      addTearDown(enabled.dispose);
      source.emitSnapshot(readySnapshot(nodes: [resultNode("a")]));
      final result = controller.snapshot.nodes.firstResult!;

      expect(controller.commandsFor(result), isEmpty);
      enabled.value = true;

      expect(controller.commandsFor(result).single.command.id, command.id);
      expect(source.searches, isEmpty);
    });

    test("queues query updates while a command runs", () async {
      final source = FakeSearchSource();
      final completer = Completer<SearchCommandResult>();
      final command = searchCommand(
        id: "test.command",
        label: "Command",
        execute: (context, value, target) => completer.future,
      );
      final controller = SearchController(
        session: searchSession(source, commands: [command]),
        baseSelectors: selectors,
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(readySnapshot(nodes: [resultNode("a")]));

      expect(
        controller.executeCommand(command.id, resultId: "a"),
        SearchCommandSubmitResult.submitted,
      );
      controller.updateQuery("queued #tag");
      expect(source.searches, isEmpty);

      completer.complete(
        const SearchCommandResult.completed(
          surfaceEffect: SearchSurfaceEffect.refresh(),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      source.expectLastSearchContext(
        normalizedQuery: "queued",
        selectors: const [
          SearchParsedSelector(selectorId: "tag", key: "#", value: "tag"),
        ],
      );
    });

    test("activation completes with a typed value", () async {
      final source = FakeSearchSource();
      String? completed;
      final controller = SearchController<String>(
        session: SearchSession(
          source: source,
          interaction: SearchInteraction(
            activation: SearchActivation.custom(
              dependencies: const [],
              evaluate: (context, result) =>
                  const SearchActivationState.enabled(),
              activate: (context, result) async =>
                  SearchActivationResult.complete(result.id),
            ),
            selectionMode: SearchSelectionMode.single,
          ),
        ),
        baseSelectors: const [],
        onCompleted: (value) => completed = value,
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(readySnapshot(nodes: [resultNode("a")]));

      await controller.activate(controller.snapshot.nodes.firstResult!);

      expect(completed, "a");
    });

    test("an opened section keeps the query and selection, and forgets a "
        "preview it does not show", () {
      final source = FakeSearchSource();
      final controller = SearchController(
        session: searchSession(source),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(
        readySnapshot(
          nodes: [
            sectionNode("Books", [resultNode("a")]),
            sectionNode("Pages", [resultNode("b")]),
          ],
        ),
      );
      final [books, pages] = controller.snapshot.nodes
          .cast<SearchSectionNode>();
      controller
        ..updateQuery("story")
        ..toggleSelected("a", isMultiSelect: true)
        ..preview(books.children.firstResult)
        ..openSection(pages.id);

      expect(controller.shownNodes, [pages]);
      expect(controller.currentPreview, isNull);
      expect(controller.selectedIds, ["a"]);

      controller.closeSection();
      expect(controller.shownNodes, [books, pages]);
      expect(controller.query, "story");
      expect(controller.selectedIds, ["a"]);
      expect(source.searches, hasLength(1), reason: "only the typed query");
    });

    test("submits the highlighted result, then the selected one, then the "
        "first that is not in a closed section", () {
      final source = FakeSearchSource();
      final controller = SearchController(
        session: searchSession(source),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(
        readySnapshot(
          nodes: [
            sectionNode("Closed", [resultNode("hidden")]),
            sectionNode("Open", [resultNode("a"), resultNode("b")]),
          ],
        ),
      );
      controller.toggleSection(
        controller.shownNodes.whereType<SearchSectionNode>().first.id,
      );
      expect(controller.submitTarget?.id, "a");

      controller.toggleSelected("b", isMultiSelect: false);
      expect(controller.submitTarget?.id, "b");

      controller.preview(controller.visibleResults.first);
      expect(controller.submitTarget?.id, "a");
    });

    test("walks its highlight over the results without leaving the list", () {
      final source = FakeSearchSource();
      final controller = SearchController(
        session: searchSession(source),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(
        readySnapshot(nodes: [resultNode("a"), resultNode("b")]),
      );

      final walked = [
        for (final step in [1, 1, -1, -1])
          (controller..walk(step, from: controller.submitTarget))
              .submitTarget
              ?.id,
      ];

      expect(walked, ["b", "b", "a", "a"]);
    });

    test("tells the command that activates a result from its other "
        "commands", () {
      final source = FakeSearchSource();
      final controller = SearchController(
        session: searchSession(
          source,
          commands: [
            searchCommand(label: "Open"),
            searchCommand(id: "test.copy", label: "Copy"),
          ],
        ),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(readySnapshot(nodes: [resultNode("a")]));
      final result = controller.submitTarget!;

      expect(
        controller.primaryCommandFor(result)?.command.presentation.label,
        "Open",
      );
      expect(
        controller
            .secondaryCommandsFor(result)
            .map((resolved) => resolved.command.presentation.label),
        ["Copy"],
      );
    });

    test("selection cleanup follows projected snapshots", () {
      final source = FakeSearchSource();
      final controller = SearchController(
        session: searchSession(source),
        baseSelectors: const [],
      );
      addTearDown(controller.dispose);
      source.emitSnapshot(
        readySnapshot(nodes: [resultNode("a"), resultNode("b")]),
      );
      controller
        ..toggleSelected("a", isMultiSelect: true)
        ..toggleSelected("b", isMultiSelect: true);

      source.emitSnapshot(readySnapshot(nodes: [resultNode("b")]));

      expect(controller.selectedIds, ["b"]);
    });
  });
}

/// Shows every result only while [visible] is true.
final class _VisibleWhile implements SearchScope {
  const _VisibleWhile(this.visible);

  final ValueNotifier<bool> visible;

  @override
  Iterable<Listenable> get dependencies => [visible];

  @override
  SearchResultVisibility evaluate(
    SearchResult result,
    SearchQueryContext query,
  ) => visible.value
      ? const SearchResultVisibility.visible()
      : const SearchResultVisibility.hidden();
}
