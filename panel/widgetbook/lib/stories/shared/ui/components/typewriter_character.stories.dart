import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The typewriter that lives in the panel, large and small. Pick what it does
/// below, also while it is still busy with something else. Press what it does
/// only once again to see it again. It looks at the pointer, and hops when you
/// press it.
@widgetbook.UseCase(
  name: "Typewriter character",
  type: TypewriterCharacter,
  path: "Building blocks/Loading, empty and error",
)
Widget typewriterCharacterUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    _Character(reducedMotion: context.knobs.boolean(label: "Reduce motion")),
  ),
);

/// Every act by when it is used.
const _acts = {
  "Nothing going on, coming and going": {
    TypewriterAct.idle: "Idle",
    TypewriterAct.greeting: "Greeting",
    TypewriterAct.sayingGoodbye: "Saying goodbye",
    TypewriterAct.sleeping: "Sleeping",
    TypewriterAct.wakingUp: "Waking up",
    TypewriterAct.waiting: "Waiting",
    TypewriterAct.pointingLeft: "Pointing left",
    TypewriterAct.pointingRight: "Pointing right",
    TypewriterAct.pointingUp: "Pointing up",
    TypewriterAct.pointingDown: "Pointing down",
    TypewriterAct.hiding: "Hiding",
    TypewriterAct.coveringEyes: "Not looking at a secret",
  },
  "Busy": {
    TypewriterAct.loading: "Loading",
    TypewriterAct.writing: "Writing",
    TypewriterAct.thinking: "Thinking",
    TypewriterAct.searching: "Searching",
    TypewriterAct.saving: "Saving",
    TypewriterAct.publishing: "Publishing",
    TypewriterAct.updating: "Updating",
  },
  "It went well": {
    TypewriterAct.succeeded: "Succeeded",
    TypewriterAct.found: "Found",
    TypewriterAct.celebrating: "Celebrating",
    TypewriterAct.proud: "Proud",
  },
  "Needs attention, or went wrong": {
    TypewriterAct.surprised: "Surprised",
    TypewriterAct.confused: "Confused",
    TypewriterAct.worried: "Worried",
    TypewriterAct.locked: "Locked",
    TypewriterAct.nothingFound: "Nothing found",
    TypewriterAct.failed: "Failed",
    TypewriterAct.sad: "Sad",
    TypewriterAct.disconnected: "Disconnected",
    TypewriterAct.reconnecting: "Reconnecting",
  },
};

class _Character extends HookWidget {
  const _Character({required this.reducedMotion});

  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final act = useState(TypewriterAct.idle);
    void perform(TypewriterAct next) {
      if (next != act.value) {
        act.value = next;
        return;
      }
      // It does nothing new when it is asked for what it did last.
      act.value = TypewriterAct.idle;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) act.value = next;
      });
    }

    final spacing = context.spacing;
    final character = TypewriterCharacter(doing: act.value);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
      child: Padding(
        padding: EdgeInsets.all(spacing.space4),
        child: LayoutBuilder(
          builder: (context, place) => Column(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(child: character),
                    SizedBox(width: 120, child: character),
                  ],
                ),
              ),
              SizedBox(height: spacing.space4),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: place.maxHeight * 0.55),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: spacing.space3,
                    children: [
                      Button(
                        label: "Next",
                        size: ButtonSize.small,
                        onPressed: () => perform(
                          TypewriterAct.values[(act.value.index + 1) %
                              TypewriterAct.values.length],
                        ),
                      ),
                      for (final MapEntry(key: usedFor, value: acts)
                          in _acts.entries) ...[
                        Text(
                          usedFor,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Wrap(
                          spacing: spacing.space2,
                          runSpacing: spacing.space2,
                          children: [
                            for (final MapEntry(key: one, value: name)
                                in acts.entries)
                              ToggleChip(
                                label: name,
                                selected: act.value == one,
                                onChanged: (_) => perform(one),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
