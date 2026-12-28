import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

const _connections = {
  "Offline": RealmConnectionState.offline,
  "Checking": RealmConnectionState.checking,
  "Unavailable": RealmConnectionState.unavailable,
  "Online": RealmConnectionState.online,
};

/// What covers a Realm that cannot be reached. Press the buttons below to see it
/// come and go.
@widgetbook.UseCase(
  name: "Realm unavailable",
  type: RealmSuspensionBarrier,
  path: "Library and pages/Realm",
)
Widget realmSuspensionBarrierUseCase(BuildContext context) {
  final known = context.knobs.boolean(label: "Realm known");
  final retry = context.knobs.boolean(label: "Retry");
  return Story(
    const [],
    at: PanelLocation.component(
      Switched(
        states: _connections.keys.toList(),
        builder: (context, state) => SizedBox(
          width: 720,
          height: 480,
          child: RealmSuspensionBarrier(
            interaction: RealmInteractionState(
              connectionState: _connections.values.elementAt(state),
            ),
            realm: known
                ? completeTopologyScenario().topology.realms.first
                : null,
            onRetry: retry ? () {} : null,
            child: Card(
              child: Center(
                child: Button(
                  label: "Edit dialogue",
                  strength: ButtonStrength.solid,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
