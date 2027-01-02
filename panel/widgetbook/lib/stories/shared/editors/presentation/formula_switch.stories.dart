import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

Widget formulaSwitchUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SizedBox(
      width: 480,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: _FormulaSwitchEditor(
          readOnly: context.knobs.boolean(label: "Formulas are read only"),
        ),
      ),
    ),
  ),
);

/// A list in which each row is a value or a formula, in the inspector of a
/// place to go to, which turns the player around a few times.
Widget formulaRowsUseCase(BuildContext context) => Story(
  adaServing(_turning),
  at: PanelLocation.component(
    SizedBox(
      width: 400,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: RealmEditingScene(
          builder: (context, workspace, commands) => AuthoredResourceInspection(
            resource: _turning.entries.values.single.id,
            workspace: workspace,
            commands: commands,
            commitPolicy: EditorCommitPolicy.applyResource,
          ),
        ),
      ),
    ),
  ),
);

final _turning = computedTeleport(
  yaw: chainFormula(rewardAmountType, "chain * 90"),
  turns: [
    for (final (index, turn) in [
      skir.DataValue.wrapFloat(90),
      chainFormula(rewardAmountType, "if (chain > 3) { 180 } else { 45 }"),
      chainFormula(rewardAmountType, "chain * chain / 2"),
    ].indexed)
      skir.ListItem(
        id: skir.ItemId(value: "turn$index"),
        value: turn,
      ),
  ],
);

class _FormulaSwitchEditor extends HookWidget {
  const _FormulaSwitchEditor({required this.readOnly});

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final host = useMemoized(() => _teleportHost(readOnly: readOnly), [
      readOnly,
    ]);
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(host: host);
  }
}

/// A teleport whose `speed` stays plain, while each part of its `spot` can be
/// computed.
BoundPresentationHost _teleportHost({required bool readOnly}) {
  final number = skir.TypeUse.wrapScalar(
    skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour),
  );
  final spot = skir.TypeUse.wrapNamed(typeUse("Spot"));
  var value = namedRecordOf(typeUse("Teleport"), {
    "speed": skir.DataValue.wrapFloat(1),
    "spot": plainChainVar(
      spot,
      namedRecordOf(typeUse("Spot"), {
        "x": skir.DataValue.wrapFloat(12.5),
        "yaw": chainFormula(number, "chain * 90"),
      }),
    ),
  });
  return BoundPresentationHost(
    catalog: authoredCatalog([
      ...formulaTypes,
      declaredRecord(
        "Spot",
        fields: {
          for (final field in ["x", "yaw"]) field: number.portableTemplate,
        },
      ),
      declaredRecord(
        "Teleport",
        fields: {
          "speed": number.portableTemplate,
          "spot": skir.TypeUse.wrapNamed(chainVar(spot)).portableTemplate,
        },
      ),
    ]),
    root: () => presentationNode(
      "teleport",
      skir.PresentationElement.wrapRemainingFields(
        skir.RemainingFieldsElement.defaultInstance,
      ),
    ),
    readOnly: readOnly,
    bindings: [
      BoundPresentationBinding(
        id: configuredValueBindingId,
        use: skir.TypeUse.wrapNamed(typeUse("Teleport")),
        read: (path) => value.editorValueAt(path),
        write: (path, next) {
          value = value.replacingEditorValue(path, next)!;
          return const PortablePresentationWriteApplied();
        },
      ),
    ],
    budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 100),
  );
}
