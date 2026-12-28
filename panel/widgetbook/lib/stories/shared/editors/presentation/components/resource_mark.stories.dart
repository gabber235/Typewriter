import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Resource mark",
  type: ResourceMark,
  path: "Building blocks/Colors and icons",
)
Widget resourceMarkUseCase(BuildContext context) =>
    Story(const [], at: PanelLocation.component(const _Marks()));

class _Marks extends StatelessWidget {
  const _Marks();

  static const _kinds = [
    ("Join event", "material-symbols:door-open", 0xffc98a1b),
    ("Message", "material-symbols:mail", 0xff5e7ce2),
    ("Gate", "material-symbols:shield", 0xff2e9e83),
    // No icon has this name, so its letter stands in for it.
    ("Unknown", "material-symbols:there-is-no-such-icon", 0xffb0508a),
  ];

  @override
  Widget build(BuildContext context) => Table(
    defaultColumnWidth: const FixedColumnWidth(120),
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    children: [
      TableRow(
        children: [
          for (final word in ["", "Begins", "Goes on", "Chooses"])
            Padding(
              padding: EdgeInsets.all(context.spacing.space2),
              child: Text(word),
            ),
        ],
      ),
      for (final (kind, icon, color) in _kinds)
        TableRow(
          children: [
            Text(kind),
            for (final flow in ResourceFlow.values)
              Padding(
                padding: EdgeInsets.all(context.spacing.space2),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ResourceMark(
                    appearance: skir.ResourceAppearance(
                      label: kind,
                      accent: Color(color).toSkirColor(),
                      icon: skir.Icon.wrapIconify(icon),
                    ),
                    kind: kind,
                    flow: flow,
                    ground: context.colors.surface,
                  ),
                ),
              ),
          ],
        ),
    ],
  );
}
