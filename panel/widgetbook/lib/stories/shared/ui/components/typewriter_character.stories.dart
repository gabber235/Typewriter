import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The typewriter that lives in the panel, large and small. Pick what it does
/// below, also while it is still busy with something else. It looks at the
/// pointer, and hops when you press it.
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

const _acts = [
  (TypewriterAct.idle, "Idle"),
  (TypewriterAct.loading, "Loading"),
  (TypewriterAct.succeeded, "Succeeded"),
  (TypewriterAct.failed, "Failed"),
];

class _Character extends HookWidget {
  const _Character({required this.reducedMotion});

  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final state = useState(0);
    final character = TypewriterCharacter(doing: _acts[state.value].$1);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: character,
              ),
            ),
            SizedBox(width: 120, child: character),
            SizedBox(height: context.spacing.space6),
            Switchboard(
              states: [for (final (_, name) in _acts) name],
              state: state.value,
              onChanged: (next) => state.value = next,
            ),
          ],
        ),
      ),
    );
  }
}
