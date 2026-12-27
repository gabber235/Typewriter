import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// A list that changes while you look at it. Rows make room, leave, and move
/// to another place. The title and the empty state follow along.
@widgetbook.UseCase(
  name: "Animated list",
  type: AnimatedSliverList,
  path: "Building blocks/Motion",
)
Widget animatedSectionsUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    AnimatedSectionsStory(
      atOnce: context.knobs.int.slider(
        label: "Rows at once",
        initialValue: 1,
        min: 1,
        max: 5,
      ),
      onTop: context.knobs.boolean(label: "Add on top", initialValue: true),
      reducedMotion: context.knobs.boolean(label: "Reduce motion"),
    ),
  ),
);

const _names = [
  "Ada Lovelace",
  "Grace Hopper",
  "Alan Turing",
  "Margaret Hamilton",
  "Dennis Ritchie",
  "Barbara Liskov",
  "Edsger Dijkstra",
  "Katherine Johnson",
];

class AnimatedSectionsStory extends HookWidget {
  const AnimatedSectionsStory({
    this.atOnce = 1,
    this.onTop = true,
    this.reducedMotion = false,
    super.key,
  });

  /// How many rows come or go with one press.
  final int atOnce;
  final bool onTop;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final items = useState(<int>[0, 1, 2]);
    final next = useRef(3);
    void add() {
      final added = [for (var i = 0; i < atOnce; i++) next.value++];
      items.value = onTop
          ? [...added.reversed, ...items.value]
          : [...items.value, ...added];
    }

    final some = items.value.isNotEmpty;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
      child: SizedBox(
        width: 520,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space4,
          children: [
            Wrap(
              spacing: context.spacing.space2,
              runSpacing: context.spacing.space2,
              children: [
                Button(
                  label: "Add",
                  icon: const Icones(MaterialSymbols.add_rounded),
                  strength: ButtonStrength.solid,
                  onPressed: add,
                ),
                Button(
                  label: "Remove",
                  onPressed: some
                      ? () => items.value = items.value.skip(atOnce).toList()
                      : null,
                ),
                Button(
                  label: "Shuffle",
                  onPressed: items.value.length > 1
                      ? () => items.value = [...items.value]..shuffle()
                      : null,
                ),
                Button(
                  label: "Clear",
                  onPressed: some ? () => items.value = [] : null,
                ),
              ],
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverStaggerScope(
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverAnimatedContent(
                          child: some
                              ? const SectionTitle(title: "Join requests")
                              : null,
                        ),
                        SliverAnimatedGap(
                          extent: some ? context.spacing.space3 : 0,
                        ),
                        AnimatedSliverList<int>(
                          items: items.value,
                          identity: (item) => item,
                          itemBuilder: (context, item) => _Request(
                            name: _names[item % _names.length],
                            onAnswer: () => items.value = [
                              for (final other in items.value)
                                if (other != item) other,
                            ],
                          ),
                        ),
                        SliverAnimatedContent(
                          child: some
                              ? null
                              : const SizedBox(
                                  height: 360,
                                  child: StandIn(
                                    title: "No join requests",
                                    text: "Whoever asks to join shows up here.",
                                    behind: ShimmerRows(
                                      row: joinRequestShimmer,
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Request extends StatelessWidget {
  const _Request({required this.name, required this.onAnswer});

  final String name;
  final VoidCallback onAnswer;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final color =
        Colors.primaries[name.length * 7 % Colors.primaries.length].shade300;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.contentPrimary.withValues(alpha: 0.05),
          borderRadius: context.shapes.mediumBorderRadius,
        ),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space3),
          child: Row(
            spacing: context.spacing.space3,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color,
                child: Text(
                  name[0],
                  style: texts.labelLarge?.copyWith(color: color.on(context)),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: texts.labelLarge),
                    Text(
                      "Wants to join",
                      style: texts.bodySmall?.copyWith(
                        color: context.colors.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Button.icon(
                label: "Decline $name",
                icon: const Icones(MaterialSymbols.close_rounded),
                onPressed: onAnswer,
              ),
              Button.icon(
                label: "Approve $name",
                icon: const Icones(MaterialSymbols.check),
                onPressed: onAnswer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
