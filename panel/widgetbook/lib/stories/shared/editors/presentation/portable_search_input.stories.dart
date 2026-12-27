import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// A reward field with its choices open.
@widgetbook.UseCase(
  name: "Search field",
  type: PortableSearchInput,
  path: "Search/Search window",
)
Widget authoredSearchInputUseCase(BuildContext context) {
  final width = context.knobs.double.slider(
    label: "Search width",
    initialValue: 360,
    min: 240,
    max: 700,
  );
  final choices = context.knobs.object.segmented(
    label: "Choices",
    options: const ["Rewards", "None", "Servers"],
    initialOption: "Rewards",
  );
  final readOnly = context.knobs.boolean(label: "Read only");
  final customValue = context.knobs.boolean(label: "Allow custom choices");
  return Story(
    const [],
    presses: readOnly
        ? const []
        : context.knobs.startsOpen([Press.first<PortableSearchInput>()]),
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: choices == "Servers"
            ? _ReportedStory(readOnly: readOnly)
            : _SearchInputStory(
                key: ValueKey((readOnly, customValue, choices)),
                readOnly: readOnly,
                customValue: customValue,
                rewards: choices == "Rewards",
              ),
      ),
    ),
  );
}

/// A world field whose choices come from the game servers: one they agree on,
/// one that differs, one an offline server lacks and one nobody can use.
final class _ReportedStory extends HookWidget {
  const _ReportedStory({required this.readOnly});

  final bool readOnly;

  static final _target = skir.ExpressionBindingId(value: "target");
  static final _servers = FakeReportingServers([
    reportedRow(
      "minecraft:overworld",
      servers: [
        reportedOn("Lobby", detail: "from height -64 to 319"),
        reportedOn("Survival", detail: "from height -64 to 319"),
      ],
    ),
    reportedRow(
      "quests:arena",
      servers: [
        reportedOn("Lobby", detail: "from height 0 to 255"),
        reportedOn("Survival", detail: "from height -64 to 319"),
      ],
    ),
    reportedRow(
      "quests:castle",
      servers: [
        reportedOn("Lobby"),
        reportedOn("Survival", connected: false, says: skir.ServerFact.missing),
      ],
      refusal: "Does not exist on Survival.",
    ),
  ], guidance: "Creative never told what it has.");

  @override
  Widget build(BuildContext context) {
    final value = useRef(skir.DataValue.wrapStringValue("minecraft:overworld"));
    final host = useMemoized(
      () => BoundPresentationHost(
        catalog: skir.EditorCatalog.defaultInstance.asTrustedLocalCatalog(),
        root: () => skir.PresentationNode(
          nodeId: "world.search",
          properties: skir.PresentationProperties.defaultInstance,
          element: skir.PresentationElement.wrapSearchInput(
            searchControl(
              control: skir.BoundControl(
                binding: skir.BindingRef(
                  bindingId: _target,
                  path: editorRootPath,
                ),
                label: skir.ExpressionNode.wrapLiteral(
                  skir.DataValue.wrapStringValue("World"),
                ),
                description: null,
                prefix: null,
                semanticLabel: null,
              ),
              provider: skir.SearchProvider.createReported(
                type: reportedTestType,
              ),
              queryBinding: declareNamedBinding("query", textTemplate),
              summaryBinding: declareNamedBinding("summary", textTemplate),
              maximumExtent: 400,
            ),
          ),
          header: null,
        ),
        bindings: [
          BoundPresentationBinding(
            id: _target,
            use: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
            read: (_) => value.value,
            write: (_, next) async {
              value.value = next;
              return const PortablePresentationWriteApplied();
            },
          ),
        ],
        budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 1000),
        reported: _servers.openReportedRows,
        readOnly: readOnly,
      ),
      [readOnly],
    );
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(host: host);
  }
}

/// A reward field that searches a fixed list of rewards and keeps the one
/// the user chooses.
final class _SearchInputStory extends HookWidget {
  const _SearchInputStory({
    required this.readOnly,
    required this.customValue,
    required this.rewards,
    super.key,
  });

  final bool readOnly;
  final bool customValue;
  final bool rewards;

  static final _target = skir.ExpressionBindingId(value: "target");
  static final _row = skir.ExpressionBindingId(value: "row");
  static final _rowRead = skir.ExpressionNode.createInput(
    binding: _row,
    path: skir.ValuePath(segments: const []),
  );

  /// The [rewards] whose name contains the query, whatever its case.
  static skir.ExpressionNode _matching(skir.DataValue rewards) => portableCall(
    "collection.filter",
    [
      skir.ExpressionNode.wrapLiteral(rewards),
      skir.ExpressionNode.createLambda(
        arity: 1,
        body: portableCall("value.equals", [
          portableCall("value.equals", [
            portableCall("text.index_of", [
              portableCall("text.lower", [
                skir.ExpressionNode.createLocal(
                  depth: 0,
                  slot: 0,
                  path: editorRootPath,
                ),
              ]),
              portableCall("text.lower", [
                inputExpression(declareNamedBinding("query", textTemplate).id),
              ]),
              integerLiteral(0),
            ]),
            integerLiteral(-1),
          ]),
          skir.ExpressionNode.wrapLiteral(skir.DataValue.wrapBoolean(false)),
        ]),
      ),
    ],
  );

  static skir.SearchControl _control({required bool rewards}) =>
      skir.SearchControl(
        control: skir.BoundControl(
          binding: skir.BindingRef(
            bindingId: _target,
            path: skir.ValuePath(segments: const []),
          ),
          label: skir.ExpressionNode.wrapLiteral(
            skir.DataValue.wrapStringValue("Reward"),
          ),
          description: null,
          prefix: null,
          semanticLabel: null,
        ),
        selectionMode: skir.SearchSelectionMode.single,
        queryBinding: declareNamedBinding("query", textTemplate),
        summaryBinding: declareNamedBinding("summary", textTemplate),
        maximumExtent: skir.ExpressionNode.wrapLiteral(
          skir.DataValue.wrapInteger("280"),
        ),
        provider: skir.SearchProvider.createStaticValues(
          values: _matching(
            skir.DataValue.createListValue(
              items: [
                if (rewards) ...[
                  skir.ListItem(
                    id: skir.ItemId(value: "coin"),
                    value: skir.DataValue.wrapStringValue("Coin reward"),
                  ),
                  skir.ListItem(
                    id: skir.ItemId(value: "experience"),
                    value: skir.DataValue.wrapStringValue("Experience reward"),
                  ),
                ],
              ],
            ),
          ),
          key: _rowRead,
          result: skir.SearchResultMapping(
            rowBinding: declareBinding(_row, textTemplate),
            keyBinding: declareNamedBinding("key", textTemplate),
            selectedValue: _rowRead,
            presentation: presentationText("reward.result", _rowRead),
            label: _rowRead,
          ),
          selectors: const [],
        ),
        summary: null,
        placeholder: skir.ExpressionNode.wrapLiteral(
          skir.DataValue.wrapStringValue("Find a reward"),
        ),
        customValue: null,
        initialQuery: null,
        appearance:
            (skir.InputAppearance.mutable()
                  ..density = skir.ControlDensity.compact
                  ..valueStyle = (skir.InputTextStyle.mutable()..weight = 500)
                      .toFrozen())
                .toFrozen(),
        content:
            (skir.InputContent.mutable()
                  ..placeholder = skir.ExpressionNode.wrapLiteral(
                    skir.DataValue.wrapStringValue("Find a reward"),
                  ))
                .toFrozen(),
        popup:
            (skir.PopupAppearance.mutable()
                  ..maximumWidth = skir.ExpressionNode.wrapLiteral(
                    skir.DataValue.wrapFloat(480),
                  )
                  ..maximumExtent = skir.ExpressionNode.wrapLiteral(
                    skir.DataValue.wrapFloat(320),
                  ))
                .toFrozen(),
        popupSide: skir.PopupSide.below,
        emptyText: skir.ExpressionNode.wrapLiteral(
          skir.DataValue.wrapStringValue("No matching rewards"),
        ),
        loadingText: skir.ExpressionNode.wrapLiteral(
          skir.DataValue.wrapStringValue("Finding rewards"),
        ),
        empty: null,
        loading: null,
      );

  @override
  Widget build(BuildContext context) {
    final value = useRef(skir.DataValue.wrapStringValue("Coin reward"));
    final control = _control(rewards: rewards);
    final host = useMemoized(
      () => BoundPresentationHost(
        readOnly: readOnly,
        catalog: skir.EditorCatalog.defaultInstance.asTrustedLocalCatalog(),
        root: () => skir.PresentationNode(
          nodeId: "reward.search",
          properties: skir.PresentationProperties.defaultInstance,
          element: skir.PresentationElement.wrapSearchInput(
            (control.toMutable()
                  ..customValue = customValue
                      ? skir.ExpressionNode.createInput(
                          binding: control.queryBinding.id,
                          path: editorRootPath,
                        )
                      : null)
                .toFrozen(),
          ),
          header: null,
        ),
        bindings: [
          BoundPresentationBinding(
            id: _target,
            use: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
            read: (_) => value.value,
            write: (_, next) async {
              value.value = next;
              return const PortablePresentationWriteApplied();
            },
          ),
        ],
        budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 1000),
      ),
    );
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(host: host);
  }
}
