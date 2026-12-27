import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// One place in all its states. It keeps the shape of its content while it
/// loads, when it turns out empty and when it fails, so nothing jumps.
@widgetbook.UseCase(
  name: "Loading, empty and failed",
  type: StandIn,
  path: "Building blocks/Loading, empty and error",
)
Widget standInUseCase(BuildContext context) {
  final cards = context.knobs.object.segmented(
    label: "Content",
    options: const ["List", "Cards"],
    initialOption: "List",
  );
  return Story(
    const [],
    at: PanelLocation.component(_Place(cards: cards == "Cards")),
  );
}

class _Place extends HookWidget {
  const _Place({required this.cards});

  final bool cards;

  @override
  Widget build(BuildContext context) {
    final state = useState(0);
    final shapes = cards
        ? const ShimmerCards()
        : const ShimmerRows(row: memberShimmer);
    return SizedBox(
      width: 760,
      height: 560,
      child: Column(
        spacing: context.spacing.space6,
        children: [
          Switchboard(
            states: const ["Loading", "Empty", "Failed"],
            state: state.value,
            onChanged: (next) => state.value = next,
          ),
          Expanded(
            child: switch (state.value) {
              0 => ShimmerFill(child: shapes),
              1 => StandIn(
                title: cards ? "No services connected" : "No members yet",
                text: cards
                    ? "Start a Typewriter service and enter its token above."
                    : "Share a join code to invite someone.",
                behind: shapes,
                action: cards
                    ? null
                    : Button(
                        label: "New join code",
                        icon: const Icones(MaterialSymbols.add_rounded),
                        strength: ButtonStrength.solid,
                        onPressed: () {},
                      ),
              ),
              _ => ErrorScreen(
                title: cards ? "Services did not load" : "Members did not load",
                details: "The Realm did not answer within 10 seconds.",
                behind: shapes,
                action: Button(
                  label: "Try again",
                  strength: ButtonStrength.solid,
                  onPressed: () => state.value = 0,
                ),
              ),
            },
          ),
        ],
      ),
    );
  }
}
