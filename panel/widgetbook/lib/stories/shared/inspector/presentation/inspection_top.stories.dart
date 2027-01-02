import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

const _tabs = ["Book", "Imports", "Reuse", "Configuration"];

/// The top of an inspector has the color of what it is about. The tab that is
/// open runs into the page below, and the arrow keys go from tab to tab. A tab
/// with something wrong on its page says so.
@widgetbook.UseCase(
  name: "Top with tabs",
  type: InspectionTop,
  path: "Inspector/Layout and text",
)
Widget inspectionTopUseCase(BuildContext context) {
  final accent = context.knobs.color(
    label: "Color",
    initialValue: const Color(0xffd32f2f),
  );
  final count = context.knobs.int.slider(
    label: "Tabs",
    initialValue: 2,
    min: 1,
    max: _tabs.length,
  );
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 400,
    min: 200,
    max: 640,
  );
  final wrong = context.knobs.boolean(label: "Something is wrong");
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: TabsPlace(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InspectionTop(
                accent: accent,
                title: InspectionTitle(
                  picture: InspectionPicture(
                    icon: const Icon(Icons.auto_stories_rounded),
                    color: accent,
                  ),
                  title: "The keeper's request",
                  below: const Text("Book in Lighthouse"),
                  end: Button.icon(
                    label: "More actions",
                    size: ButtonSize.small,
                    icon: const Icon(Icons.more_horiz_rounded),
                    onPressed: () {},
                  ),
                ),
              ),
              _Page(tabs: _tabs.take(count).toList(), wrong: wrong),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Page extends HookWidget {
  const _Page({required this.tabs, required this.wrong});

  final List<String> tabs;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final place = TabsPlace.maybeOf(context)!;
    final owner = useMemoized(Object.new);
    final chosen = useState(tabs.first);
    final open = tabs.contains(chosen.value) ? chosen.value : tabs.first;
    place.show(
      owner,
      tabs.length < 2
          ? null
          : (
              tabs: [
                for (final tab in tabs)
                  TabEntry(
                    id: tab,
                    label: tab,
                    problems: wrong && tab == tabs.last ? 2 : 0,
                    severe: true,
                  ),
              ],
              selected: open,
              onSelected: (tab) => chosen.value = tab,
            ),
    );
    return Padding(
      padding: EdgeInsets.all(context.spacing.space3),
      child: Block(child: Text(open)),
    );
  }
}
