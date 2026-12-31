part of "../portable_presentation_renderer.dart";

/// Renders stacks, sizes and transforms. Values that follow interaction state
/// resolve through [PresentationValueEnvironment], so they change with the
/// nearest [PresentationInteractionScope] and animate with the transition the
/// presentation declares for the entered state.
extension _PortablePaintRendering on PortablePresentationNodeRenderer {
  Widget _renderStack(
    skir.StackChildrenElement element,
    PortablePresentationScope childScope,
  ) {
    final AlignmentGeometry alignment;
    try {
      alignment = switch (element.alignment) {
        final value? => _presentationAlignment(value),
        null => AlignmentDirectional.topStart,
      };
    } on PresentationValueFailure catch (failure) {
      return _diagnostic(failure.message);
    }
    final stack = Stack(
      alignment: alignment,
      clipBehavior: Clip.none,
      children: [
        for (final child in element.children)
          switch (child) {
            skir.StackChild_flowWrapper(:final value) =>
              PortablePresentationNodeRenderer(node: value, scope: childScope),
            skir.StackChild_positionedWrapper(:final value) =>
              _PortablePositioned(child: value, scope: childScope),
            _ => _diagnostic("The stack child is unavailable"),
          },
      ],
    );
    if (element.children.any((child) => child is skir.StackChild_flowWrapper)) {
      return stack;
    }
    // Without flow children the stack takes the incoming bounds, which must be
    // finite.
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.hasBoundedWidth && constraints.hasBoundedHeight
          ? stack
          : _diagnostic(
              "A stack of only positioned children needs a bounded size",
            ),
    );
  }

  Widget _renderSize(
    skir.SizeLayout layout,
    PortablePresentationScope childScope,
  ) {
    double? bound(skir.ExpressionNode? expression) {
      if (expression == null) return null;
      final value = _number(childScope, expression);
      if (value == null || !value.isFinite || value < 0) {
        throw const PresentationValueFailure(
          "Sizes must be finite and nonnegative",
        );
      }
      return value;
    }

    final BoxConstraints constraints;
    try {
      final width = bound(layout.width);
      final height = bound(layout.height);
      final minimumWidth = width ?? bound(layout.minimumWidth) ?? 0;
      final maximumWidth = width ?? bound(layout.maximumWidth);
      final minimumHeight = height ?? bound(layout.minimumHeight) ?? 0;
      final maximumHeight = height ?? bound(layout.maximumHeight);
      if ((maximumWidth != null && minimumWidth > maximumWidth) ||
          (maximumHeight != null && minimumHeight > maximumHeight)) {
        throw const PresentationValueFailure(
          "A minimum size cannot exceed its maximum",
        );
      }
      constraints = BoxConstraints(
        minWidth: minimumWidth,
        maxWidth: maximumWidth ?? double.infinity,
        minHeight: minimumHeight,
        maxHeight: maximumHeight ?? double.infinity,
      );
    } on PresentationValueFailure catch (failure) {
      return _diagnostic(failure.message);
    }
    return ConstrainedBox(
      constraints: constraints,
      child: PortablePresentationNodeRenderer(
        node: layout.child,
        scope: childScope,
        fillAvailableSpace:
            fillAvailableSpace ||
            (layout.width != null && layout.height != null),
      ),
    );
  }

  Widget _renderTransform(
    skir.TransformLayout layout,
    PortablePresentationScope childScope,
  ) => _PortableTransform(
    layout: layout,
    scope: childScope,
    child: PortablePresentationNodeRenderer(
      node: layout.child,
      scope: childScope,
      fillAvailableSpace: fillAvailableSpace,
    ),
  );
}

/// A stack child placed by insets that follow interaction state. Changes
/// animate with the duration and curve the transition policy chooses for the
/// entered state.
final class _PortablePositioned extends StatelessWidget {
  const _PortablePositioned({required this.child, required this.scope});

  final skir.PositionedStackChild child;
  final PortablePresentationScope scope;

  @override
  Widget build(BuildContext context) {
    final environment = PresentationValueEnvironment.of(context);
    double? inset(skir.PresentationNumber? value) =>
        value == null ? null : environment.number(value, scope);
    try {
      final start = inset(child.start);
      final end = inset(child.end);
      final width = inset(child.width);
      final top = inset(child.top);
      final bottom = inset(child.bottom);
      final height = inset(child.height);
      if ([start, end, width].nonNulls.length > 2 ||
          [top, bottom, height].nonNulls.length > 2) {
        throw const PresentationValueFailure(
          "A positioned child declares at most two bounds per axis",
        );
      }
      final motion = environment.motion(child.transition, scope);
      return _Moving(
        to: [start, end, width, top, bottom, height],
        motion: motion,
        between: (from, to, share) => [
          for (final (index, value) in to.indexed)
            // A bound that was not there has nowhere to come from.
            if (value != null && from[index] != null)
              lerpDouble(from[index], value, share)
            else
              value,
        ],
        builder: (context, bounds, child) => PositionedDirectional(
          start: bounds[0],
          end: bounds[1],
          width: _notNegative(bounds[2]),
          top: bounds[3],
          bottom: bounds[4],
          height: _notNegative(bounds[5]),
          child: child!,
        ),
        child: PortablePresentationNodeRenderer(
          node: child.child,
          scope: scope,
          // It takes the height of what it holds when nothing else gives one.
          fillAvailableSpace: height != null || (top != null && bottom != null),
        ),
      );
    } on PresentationValueFailure catch (failure) {
      return _diagnostic(failure.message);
    }
  }
}

/// A size that springs past nothing stays at nothing.
double? _notNegative(double? size) => size == null ? null : max(0, size);

/// Moves what it builds to [to] with [motion], and always from where it is.
///
/// A [TweenAnimationBuilder] reads the place it left with the curve of the new
/// motion, and so it jumps when it is interrupted by another one.
class _Moving<T> extends HookWidget {
  const _Moving({
    required this.to,
    required this.motion,
    required this.between,
    required this.builder,
    required this.child,
  });

  final T to;
  final PresentationMotion motion;
  final T Function(T from, T to, double share) between;
  final ValueWidgetBuilder<T> builder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = useAnimationController(initialValue: 1);
    final way = useRef((from: to, to: to, curve: motion.curve));
    T now() {
      final (:from, to: end, :curve) = way.value;
      return time.value == 1
          ? end
          : between(from, end, curve.transform(time.value));
    }

    if (!const DeepCollectionEquality().equals(way.value.to, to)) {
      way.value = (from: now(), to: to, curve: motion.curve);
      if (motion.duration == Duration.zero) {
        time.value = 1;
      } else {
        time.duration = motion.duration;
        unawaited(time.forward(from: 0));
      }
    }
    return AnimatedBuilder(
      animation: time,
      child: child,
      builder: (context, child) => builder(context, now(), child),
    );
  }
}

/// The animatable parts of a transform; rotations in turns.
@freezed
abstract class _TransformValues with _$TransformValues {
  const factory _TransformValues({
    required double scale,
    required double rotateX,
    required double rotateY,
    required double rotateZ,
    required double translateX,
    required double translateY,
  }) = __TransformValues;

  const _TransformValues._();

  _TransformValues lerp(_TransformValues end, double t) => _TransformValues(
    scale: lerpDouble(scale, end.scale, t)!,
    rotateX: lerpDouble(rotateX, end.rotateX, t)!,
    rotateY: lerpDouble(rotateY, end.rotateY, t)!,
    rotateZ: lerpDouble(rotateZ, end.rotateZ, t)!,
    translateX: lerpDouble(translateX, end.translateX, t)!,
    translateY: lerpDouble(translateY, end.translateY, t)!,
  );

  Matrix4 matrix(double perspective) {
    const turn = 2 * pi;
    return Matrix4.identity()
      ..setEntry(3, 2, perspective)
      ..translateByDouble(translateX, translateY, 0, 1)
      ..rotateX(rotateX * turn)
      ..rotateY(rotateY * turn)
      ..rotateZ(rotateZ * turn)
      ..scaleByDouble(scale, scale, 1, 1)
      // Flat again for what is around it. Otherwise something turned inside of
      // something seen in perspective shows its edge.
      ..setRow(2, Vector4(0, 0, 1, 0));
  }
}

/// Paints its child transformed by values that follow interaction state.
/// Layout and hit testing keep the untransformed bounds, so the host's hover
/// and press region does not move with the paint.
final class _PortableTransform extends StatelessWidget {
  const _PortableTransform({
    required this.layout,
    required this.scope,
    required this.child,
  });

  final skir.TransformLayout layout;
  final PortablePresentationScope scope;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final environment = PresentationValueEnvironment.of(context);
    double value(skir.PresentationNumber? number, double fallback) =>
        number == null ? fallback : environment.number(number, scope);
    try {
      if (!layout.perspective.isFinite) {
        throw const PresentationValueFailure(
          "Transform perspective must be finite",
        );
      }
      final target = _TransformValues(
        scale: value(layout.scale, 1),
        rotateX: value(layout.rotateX, 0),
        rotateY: value(layout.rotateY, 0),
        rotateZ: value(layout.rotateZ, 0),
        translateX: value(layout.translateX, 0),
        translateY: value(layout.translateY, 0),
      );
      final motion = environment.motion(layout.transition, scope);
      final origin = _presentationAlignment(layout.origin);
      return _Moving(
        to: target,
        motion: motion,
        between: (from, to, share) => from.lerp(to, share),
        child: child,
        builder: (context, values, child) => Transform(
          alignment: origin.resolve(Directionality.of(context)),
          transform: values.matrix(layout.perspective),
          transformHitTests: false,
          child: child,
        ),
      );
    } on PresentationValueFailure catch (failure) {
      return _diagnostic(failure.message);
    }
  }
}
