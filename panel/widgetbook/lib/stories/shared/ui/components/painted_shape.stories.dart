import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The focus ring finds the shape of whatever it is around by itself: round,
/// tilted, seen in perspective or made of several parts. What a person picks
/// up leaves the same line behind, in dashes.
@widgetbook.UseCase(
  name: "A ring around any shape",
  type: ShapeRing,
  path: "Around every page/Keyboard",
)
Widget shapeRingUseCase(BuildContext context) {
  final shown = context.knobs.boolean(
    label: "Has the keyboard",
    initialValue: true,
  );
  final gone = context.knobs.boolean(label: "Picked up");
  return Story(
    const [],
    at: PanelLocation.component(
      Center(
        child: Wrap(
          spacing: 48,
          runSpacing: 48,
          children: [
            for (final shape in _shapes)
              SizedBox(
                width: 160,
                height: 160,
                child: ShapeRing(
                  shown: shown,
                  child: ShapeLeftBehind(
                    gone: gone,
                    child: Center(child: shape),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

final _shapes = [
  const _Block(width: 110, height: 140, corners: 12),
  Transform.rotate(
    angle: 0.2,
    child: const _Block(width: 110, height: 110, corners: 4),
  ),
  Transform(
    alignment: Alignment.centerLeft,
    transform: Matrix4.identity()
      ..setEntry(3, 2, 0.004)
      ..rotateY(0.7),
    child: const _Block(width: 130, height: 130, corners: 12),
  ),
  const _Block(width: 120, height: 120, corners: 60),
  const Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      _Block(width: 150, height: 60, corners: 30),
      _Block(width: 60, height: 150, corners: 8),
    ],
  ),
  const Text("Only words"),
];

class _Block extends StatelessWidget {
  const _Block({
    required this.width,
    required this.height,
    required this.corners,
  });

  final double width;
  final double height;
  final double corners;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.contentBrand,
      borderRadius: BorderRadius.circular(corners),
    ),
    child: SizedBox(width: width, height: height),
  );
}
