import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("each value tells what its servers say, and the keyboard "
      "chooses one", (tester) async {
    final (panel, written) = await _show(tester, [
      reportedRow(
        "arena",
        servers: [
          reportedOn("Lobby", detail: "to 255"),
          reportedOn("Survival", connected: false, detail: "to 319"),
        ],
      ),
    ], guidance: "Creative never reported.");

    await panel.searchInput.open();
    expect(panel.shows("Lobby: to 255"), isTrue);
    expect(panel.shows("Survival (offline): to 319"), isTrue);
    expect(panel.shows("Creative never reported."), isTrue);

    await panel.fieldAt(0).focus();
    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);
    expect(written.value, skir.DataValue.wrapStringValue("arena"));
  });

  testWidgets("a value a server lacks shows why it cannot be chosen", (
    tester,
  ) async {
    final (panel, written) = await _show(tester, [
      reportedRow(
        "castle",
        servers: [
          reportedOn("Lobby"),
          reportedOn("Survival", says: skir.ServerFact.missing),
        ],
        refusal: "Does not exist on Survival.",
      ),
    ]);

    await panel.searchInput.open();
    expect(panel.shows("Does not exist on Survival."), isTrue);

    await tester.tapAt(tester.getCenter(find.text("castle")));
    await panel.settle();
    expect(written.value, _nothingChosen);
    expect(panel.shows("Does not exist on Survival."), isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(written.value, _nothingChosen);
    expect(panel.shows("Does not exist on Survival."), isTrue);
  });
}

final _nothingChosen = skir.DataValue.wrapStringValue("");

/// Shows a search input over what servers report as [rows], and the value it
/// writes.
Future<(PanelDriver, ValueNotifier<skir.DataValue>)> _show(
  WidgetTester tester,
  List<skir.ReportedRow> rows, {
  String? guidance,
}) async {
  final value = ValueNotifier(_nothingChosen);
  addTearDown(value.dispose);
  final host = BoundPresentationHost(
    catalog: skir.EditorCatalog.defaultInstance.asTrustedLocalCatalog(),
    root: () => skir.PresentationNode(
      nodeId: "reported.search",
      properties: skir.PresentationProperties.defaultInstance,
      element: skir.PresentationElement.wrapSearchInput(
        searchControl(
          control: skir.BoundControl(
            formulaChoice: null,
            binding: skir.BindingRef(
              bindingId: SearchControlScenario.targetBinding,
              path: editorRootPath,
            ),
            label: null,
            description: null,
            prefix: null,
            semanticLabel: null,
          ),
          provider: skir.SearchProvider.createReported(type: reportedTestType),
          queryBinding: declareNamedBinding("query", textTemplate),
          summaryBinding: declareNamedBinding("summary", textTemplate),
          maximumExtent: 320,
        ),
      ),
      header: null,
    ),
    bindings: [
      BoundPresentationBinding(
        id: SearchControlScenario.targetBinding,
        use: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
        read: (_) => value.value,
        write: (_, next) async {
          value.value = next;
          return const PortablePresentationWriteApplied();
        },
      ),
    ],
    budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 1000),
    reported: FakeReportingServers(rows, guidance: guidance).openReportedRows,
  );
  addTearDown(host.dispose);
  final panel = await tester.showComponent(
    Scaffold(body: PortablePresentationRenderer(host: host)),
  );
  return (panel, value);
}
