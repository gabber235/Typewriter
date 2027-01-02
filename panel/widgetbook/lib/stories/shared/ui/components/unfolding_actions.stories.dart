import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

const _all = <({String label, IconData icon, String? reason})>[
  (label: "Use where I stand", icon: Icons.my_location_rounded, reason: null),
  (label: "Take me there", icon: Icons.directions_run_rounded, reason: null),
  (
    label: "Point at a block",
    icon: Icons.ads_click_rounded,
    reason: "Join the server first",
  ),
];

/// What can be done with a field besides writing in it. It stays out of the way
/// in one small button, which unfolds above itself under the pointer, and stays
/// open once pressed.
@widgetbook.UseCase(
  name: "Actions of a field",
  type: UnfoldingActions,
  path: "Inspector/Actions",
)
Widget unfoldingActionsUseCase(BuildContext context) {
  final count = context.knobs.int.slider(
    label: "Actions",
    initialValue: 3,
    min: 1,
    max: _all.length,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 348,
        child: TitledControl(
          title: const Text("Location"),
          end: UnfoldingActions(
            label: "Location",
            actions: [
              for (final action in _all.take(count))
                UnfoldingAction(
                  label: action.label,
                  icon: Icon(action.icon),
                  reason: action.reason,
                  onPressed: action.reason == null ? (_) {} : null,
                ),
            ],
          ),
          control: const Well(
            child: SizedBox(
              height: 40,
              child: Center(child: Text("12, 64, -208")),
            ),
          ),
        ),
      ),
    ),
  );
}
