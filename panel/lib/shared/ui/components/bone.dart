import "package:typewriter_panel/typewriter_panel.dart";

/// Tells a [Shimmer] what [child] looks like while its content is not there.
///
/// Text and plain boxes need none. A control that paints itself, such as a
/// button, does.
class Bone extends SingleChildRenderObjectWidget {
  /// One solid shape. What is in it does not show.
  const Bone({required this.radius, required super.child, super.key})
    : ground = false;

  /// A faint shape, with the bones of its content on it.
  const Bone.ground({required this.radius, required super.child, super.key})
    : ground = true;

  final double radius;
  final bool ground;

  @override
  RenderBone createRenderObject(BuildContext context) =>
      RenderBone(radius: radius, ground: ground);

  @override
  void updateRenderObject(BuildContext context, RenderBone renderObject) =>
      renderObject
        ..radius = radius
        ..ground = ground;
}

/// Only holds what a [Shimmer] reads from it.
class RenderBone extends RenderProxyBox {
  RenderBone({required this.radius, required this.ground});

  double radius;
  bool ground;
}

/// One shape of a [Shimmer]. A [ground] lies below others and has no light.
typedef BoneShape = ({RRect shape, bool ground});

/// Finds the shapes of everything that would be painted below [root].
///
/// It reads what is laid out and never paints it, so whatever stands there
/// needs to know nothing about it. [surface] is the color it all stands on.
List<BoneShape> collectBones(RenderObject root, {required Color surface}) {
  final bones = <BoneShape>[];

  void add(Matrix4 at, RRect shape, {bool ground = false}) {
    final place = MatrixUtils.transformRect(at, shape.outerRect);
    if (place.isEmpty || !place.isFinite) return;
    bones.add((
      shape: RRect.fromRectAndCorners(
        place,
        topLeft: shape.tlRadius,
        topRight: shape.trRadius,
        bottomLeft: shape.blRadius,
        bottomRight: shape.brRadius,
      ).scaleRadii(),
      ground: ground,
    ));
  }

  void text(Matrix4 at, RenderParagraph words) {
    final letters = words.text.toPlainText();
    // An icon from a font is one letter that no language has.
    if (letters.runes.length == 1 &&
        letters.runes.single >= 0xE000 &&
        words.size.width > 0) {
      final side = words.size.shortestSide;
      return add(
        at,
        RRect.fromRectXY(
          Rect.fromCenter(
            center: words.size.center(Offset.zero),
            width: side,
            height: side,
          ),
          side * 0.28,
          side * 0.28,
        ),
      );
    }
    final length = letters.length;
    final lines = <Rect>[];
    for (final box in words.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: length),
    )) {
      final area = box.toRect();
      if (lines.isNotEmpty && area.center.dy < lines.last.bottom) {
        lines.last = lines.last.expandToInclude(area);
      } else {
        lines.add(area);
      }
    }
    for (final line in lines) {
      final height = line.height * 0.56;
      add(
        at,
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: line.center,
            width: line.width,
            height: height,
          ),
          Radius.circular(height * 0.36),
        ),
      );
    }
  }

  void walk(RenderObject node, Matrix4 at, Color on) {
    if (node is RenderBox && !node.hasSize) return;
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderOpacity && node.opacity == 0) return;
    if (node is RenderAnimatedOpacity && node.opacity.value == 0) return;
    var below = on;
    switch (node) {
      case RenderBone(:final radius, :final ground):
        add(
          at,
          RRect.fromRectAndRadius(
            Offset.zero & node.size,
            Radius.circular(radius),
          ),
          ground: ground,
        );
        if (!ground) return;
      case RenderParagraph():
        return text(at, node);
      case RenderImage():
        return add(at, RRect.fromRectXY(Offset.zero & node.size, 4, 4));
      case RenderBox():
        if (groundOf(node) case (:final shape, :final color)?
            when color.a > 0.02 && color != on) {
          // A badge is too small for anything on it.
          final small = shape.height <= _badge && shape.width >= shape.height;
          add(at, shape, ground: !small);
          if (small) return;
          below = color;
        }
      default:
    }
    node.visitChildren((child) {
      final slot = child.parentData;
      if (slot is SliverMultiBoxAdaptorParentData && slot.keptAlive) return;
      final place = at.clone();
      node.applyPaintTransform(child, place);
      walk(child, place, below);
    });
  }

  root.visitChildren((child) {
    final at = Matrix4.identity();
    root.applyPaintTransform(child, at);
    walk(child, at, surface);
  });
  return bones;
}

/// The highest a badge or chip gets.
const _badge = 32.0;

/// The shape and color that [box] itself lays down, if it does.
({RRect shape, Color color})? groundOf(RenderBox box) {
  final area = Offset.zero & box.size;
  RRect rounded(ShapeBorder border, TextDirection? direction) =>
      switch (border) {
        RoundedRectangleBorder(:final borderRadius) =>
          borderRadius.resolve(direction).toRRect(area),
        CircleBorder() || StadiumBorder() => RRect.fromRectAndRadius(
          area,
          Radius.circular(area.shortestSide / 2),
        ),
        _ => RRect.fromRectAndRadius(area, Radius.zero),
      };
  return switch (box) {
    RenderDecoratedBox(
      decoration: BoxDecoration(
        :final color?,
        :final shape,
        :final borderRadius,
      ),
    ) =>
      (
        shape: shape == BoxShape.circle
            ? rounded(const CircleBorder(), null)
            : (borderRadius ?? BorderRadius.zero)
                  .resolve(box.configuration.textDirection)
                  .toRRect(area),
        color: color,
      ),
    RenderDecoratedBox(
      decoration: ShapeDecoration(:final color?, :final shape),
    ) =>
      (shape: rounded(shape, box.configuration.textDirection), color: color),
    RenderDecoratedBox(
      decoration: BoxDecoration(
        gradient: Gradient(colors: [final color, ...]),
        :final borderRadius,
      ),
    ) =>
      (
        shape: (borderRadius ?? BorderRadius.zero)
            .resolve(box.configuration.textDirection)
            .toRRect(area),
        color: color,
      ),
    RenderPhysicalModel(:final color, :final borderRadius) => (
      shape: (borderRadius ?? BorderRadius.zero).toRRect(area),
      color: color,
    ),
    RenderPhysicalShape(
      :final color,
      clipper: ShapeBorderClipper(:final shape, :final textDirection),
    ) =>
      (shape: rounded(shape, textDirection), color: color),
    _ => null,
  };
}
