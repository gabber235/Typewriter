import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_selectable.dart";

@widgetbook.UseCase(
  name: "Selectable cards",
  type: Selector,
  path: "Building blocks/Choices",
)
Widget selectableUseCase(BuildContext context) {
  return Story(
    const [],
    at: PanelLocation.component(const SizedBox.expand(child: _SelectorStory())),
  );
}

class _SelectableCard extends HookConsumerWidget {
  const _SelectableCard({required this.selectable});

  final StorySelectableIdentifier selectable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focusNode = useFocusNode();
    return Selector(
      selectableId: selectable,
      focusNode: focusNode,
      builder: (isSelected, isFocused, isHovered) {
        final fillOpacity = switch ((isSelected, isHovered || isFocused)) {
          (true, false) => 0.24,
          (true, true) => 0.33,
          (false, true) => 0.21,
          (false, false) => 0.12,
        };
        Color readable(Color background) =>
            selectable.color.readableOn(background, contrast: 4.9);
        // Blend against the pane before painting so the focus shadow cannot
        // change the contrast under the label.
        final fill = Color.alphaBlend(
          selectable.color.withValues(alpha: fillOpacity),
          Surface.colorOf(context),
        );
        final outline = readable(fill);
        final card = SurfaceContainer(
          duration: const Duration(milliseconds: 200),
          width: 120,
          height: 120,
          foregroundFor: (_, background) => readable(background),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(12),
            // Always there, so selecting a card never moves its content.
            border: Border.all(
              width: 2,
              color: isSelected ? outline : outline.withValues(alpha: 0),
            ),
            boxShadow: isFocused
                ? [
                    BoxShadow(
                      color: selectable.color.withValues(alpha: 0.5),
                      blurRadius: 8,
                      spreadRadius: 2,
                      blurStyle: BlurStyle.outer,
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isSelected ? Icons.check_circle : Icons.circle_outlined,
                  size: 32,
                ),
                const SizedBox(height: 8),
                Text(
                  selectable.id.formatted,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
        return Semantics(selected: isSelected, child: card);
      },
    );
  }
}

class _SelectorStory extends HookConsumerWidget {
  const _SelectorStory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectables = useState([
      for (final (index, name) in _names.indexed) _selectable(name, index),
    ]);

    return Column(
      children: [
        Padding(
          padding: const .only(right: 16, top: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [ModeDisplayWidget()],
          ),
        ),
        Expanded(
          child: InspectorScaffold(
            margin: EdgeInsets.only(top: 8, right: 8),
            child: Pane(
              id: "boxes",
              borderRadius: BorderRadius.circular(12),
              margin: EdgeInsets.only(top: 8, left: 8),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Section(
                      margin: EdgeInsets.zero,
                      child: Center(
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 24,
                          children: List.generate(
                            selectables.value.length,
                            (index) => _SelectableCard(
                              selectable: selectables.value[index],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: Button(
                      icon: const Icon(Icons.add_rounded),
                      strength: ButtonStrength.solid,
                      size: ButtonSize.large,
                      label: "New page",
                      onPressed: () {
                        final count = selectables.value.length;
                        selectables.value = [
                          ...selectables.value,
                          _selectable("Page ${count + 1}", count),
                        ];
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ActionRow(),
      ],
    );
  }
}

const _names = ["Meet the Mayor", "Village Market", "Lost Lantern"];

const _colors = [Colors.indigo, Colors.teal, Colors.deepOrange, Colors.purple];

StorySelectableIdentifier _selectable(String name, int index) =>
    StorySelectableIdentifier(
      id: name.snakeCase(),
      color: _colors[index % _colors.length],
    );
