import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// The resources an operation story selects, in selection order.
const _resources = ["Meet the Mayor", "Village Market", "Lost Lantern"];

/// What the operation does to each selected resource.
enum OperationOutcome {
  /// Every resource completes the operation.
  succeeds,

  /// The last resource refuses the operation.
  partlyFails,
}

/// The buttons an inspector has for what is selected. The first ones act on the
/// resources the knobs select, with what comes back when some of them refuse.
/// Below them stands each look an extension can give a button of its own.
@widgetbook.UseCase(
  name: "Buttons for what is selected",
  type: Button,
  path: "Inspector/Actions",
)
Widget selectionOperationsUseCase(BuildContext context) {
  final operation = context.knobs.object.segmented(
    label: "Operation",
    options: const ["Open", "Unlink"],
    initialOption: "Open",
  );
  SelectionCapability capability(Future<void> Function() run) =>
      switch (operation) {
        "Unlink" => UnbindSelectionCapability(onUnbind: run),
        _ => OpenSelectionCapability(onOpen: run),
      };
  final count = context.knobs.int.slider(
    label: "Selected resources",
    initialValue: 1,
    min: 1,
    max: _resources.length,
  );
  final outcome = context.knobs.object.segmented(
    label: "Outcome",
    options: OperationOutcome.values,
    labelBuilder: (value) => value.name.formatted,
    initialOption: OperationOutcome.succeeds,
  );
  final selection = [
    for (final (index, name) in _resources.take(count).indexed)
      OperationStorySelectable(
        name,
        capability(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (outcome == OperationOutcome.partlyFails && index == count - 1) {
            throw StateError("$name is still used by another page");
          }
        }),
      ),
  ];
  return Story(
    [selected(selection)],
    at: PanelLocation.component(
      StoryGroups(
        groups: [
          const StoryGroup("What the knobs select", [
            SizedBox(width: 320, child: InspectorOperations()),
          ]),
          StoryGroup("Filled, outlined and as text", [
            for (final variant in const [
              skir.ButtonVariant.filled,
              skir.ButtonVariant.outlined,
              skir.ButtonVariant.text,
            ])
              _operation(variant: variant),
          ]),
          StoryGroup("Not possible now, a long name, and deleting", [
            _operation(disabledReason: "The inverse reference is full"),
            _operation(
              label: "Generate dialogue variations for this selection",
            ),
            _operation(label: "Delete", destructive: true),
          ]),
          StoryGroup("Asks to hold, shortly and long", [
            _operation(
              hold: const ButtonHold.light(
                "You can undo this.",
                about: "HELLO",
              ),
            ),
            _operation(
              hold: const ButtonHold.permanent(
                "Every player starts over. This cannot be undone.",
                about: "HELLO",
              ),
            ),
          ]),
        ],
      ),
    ),
  );
}

/// The button of an action an extension declares.
Widget _operation({
  skir.ButtonVariant variant = skir.ButtonVariant.filled,
  String label = "Link with duplicate",
  String? disabledReason,
  ButtonHold? hold,
  bool destructive = false,
}) => SizedBox(
  width: 240,
  child: ResourceOperationButton(
    presentation: skir.OperationPresentation(
      inspector: skir.OperationInspector.wrapButton(variant),
      shortcut: destructive ? skir.OperationShortcut.delete : null,
      label: label,
      description: "Run the declared operation for this selection",
      icon: destructive ? "mdi:delete-outline" : "mdi:link-variant-plus",
      tone: destructive
          ? skir.HeaderActionTone.destructive
          : skir.HeaderActionTone.neutral,
      group: destructive
          ? skir.OperationGroup.destructive
          : skir.OperationGroup.organize,
      order: 0,
    ),
    disabledReason: disabledReason,
    hold: hold,
    onInvoke: () {},
  ),
);

/// A selectable resource named [name] that offers [capability].
final class OperationStorySelectable extends SelectableIdentifier {
  const OperationStorySelectable(this.name, this.capability);

  final String name;
  final SelectionCapability capability;

  @override
  String get id => name.snakeCase();

  @override
  AsyncValue<Selectable> create(Ref ref) =>
      AsyncData(_OperationSelectable(this));

  @override
  bool operator ==(Object other) =>
      other is OperationStorySelectable && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

final class _OperationSelectable
    extends InspectableSelectable<OperationStorySelectable> {
  const _OperationSelectable(this.id);

  @override
  final OperationStorySelectable id;

  @override
  String get name => id.name;

  @override
  List<SelectionCapability> get capabilities => [id.capability];

  @override
  InspectionContent buildInspection(InspectionBindingScope owners) =>
      InspectionContent(body: const SizedBox.shrink());
}
