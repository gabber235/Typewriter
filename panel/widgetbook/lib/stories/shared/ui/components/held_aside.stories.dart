import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Move the pointer over the names. What is held goes beside them, so that all
/// of them stay readable, and comes back below the pointer after that.
@widgetbook.UseCase(
  name: "Names stay free to read",
  type: HeldAside,
  path: "Library and pages/Dragging",
)
Widget heldAsideStory(BuildContext context) {
  final whole = context.knobs.boolean(
    label: "Beside the whole list",
    initialValue: true,
  );
  return Story(const [], at: PanelLocation.component(_Names(whole: whole)));
}

class _Names extends HookWidget {
  const _Names({required this.whole});

  static const _anchor = Offset(30, 18);

  final bool whole;

  @override
  Widget build(BuildContext context) {
    final at = useValueNotifier<Offset?>(null);
    final names = SizedBox(
      width: 220,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final name in const [
            "The keeper's request",
            "The lamp goes out",
            "People of the harbour",
          ])
            ReadWhileHolding(
              says: "Move to $name",
              child: SizedBox(height: 40, child: Center(child: Text(name))),
            ),
        ],
      ),
    );
    return MouseRegion(
      onHover: (event) => at.value = event.position,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: whole ? ReadWhileHolding(whole: true, child: names) : names,
          ),
          ValueListenableBuilder(
            valueListenable: at,
            child: HeldAside(
              at: at,
              anchor: _anchor,
              child: const ResourceDragFeedback(label: "Welcome", count: 2),
            ),
            builder: (_, pointer, child) {
              final box = context.findRenderObject();
              final corner = switch (pointer) {
                final pointer? when box is RenderBox && box.hasSize =>
                  box.globalToLocal(pointer) - _anchor,
                _ => const Offset(24, 24),
              };
              return Positioned(
                left: corner.dx,
                top: corner.dy,
                child: IgnorePointer(child: child),
              );
            },
          ),
        ],
      ),
    );
  }
}
