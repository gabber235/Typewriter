import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The formulas of the harbour town, each in the inspector of what holds it.
@widgetbook.UseCase(
  name: "Formulas in the inspector",
  type: AuthoredResourceInspection,
  path: "Inspector/Fields",
)
Widget formulasInInspectorUseCase(BuildContext context) {
  final shown = context.knobs.object.dropdown(
    label: "Inspected",
    options: _Shown.values,
    labelBuilder: (shown) => shown.label,
  );
  final document = switch (shown) {
    _Shown.rows => _teleport,
    _ => ExampleRealm.document,
  };
  final resource = document.entries.values
      .firstWhere(
        (entry) =>
            document.catalog.appearanceOf(entry.content).label ==
                shown.holder ||
            entry.id.value == shown.holder,
      )
      .id;
  return Story(
    [
      signedIn(ada, organization: acme),
      if (shown == _Shown.rows) realmServing(document) else exampleRealm(),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: 400,
        child: SingleChildScrollView(
          // The formula is one of the last fields, so the end shows first.
          reverse: true,
          child: RealmEditingScene(
            builder: (context, workspace, commands) =>
                AuthoredResourceInspection(
                  key: ValueKey(resource),
                  resource: resource,
                  workspace: workspace,
                  commands: commands,
                  commitPolicy: EditorCommitPolicy.applyResource,
                ),
          ),
        ),
      ),
    ),
  );
}

enum _Shown {
  change("A change of coins", "pay_reward"),
  message("A message with a value in it", "welcome"),
  condition("A condition", "says_the_light_burns"),
  rows("Rows of a list", "teleport");

  const _Shown(this.label, this.holder);

  final String label;

  /// The name of what holds the formula.
  final String holder;
}

/// A place to go to, which turns the player around a few times.
final AuthoringDocument _teleport = computedTeleport(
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
