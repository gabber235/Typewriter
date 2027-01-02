part of "../portable_presentation_renderer.dart";

class _PresentationSurface extends StatelessWidget {
  const _PresentationSurface({
    required this.style,
    required this.scope,
    required this.diagnostic,
    required this.child,
  });

  final skir.ContainerLayout style;
  final PortablePresentationScope scope;
  final Widget Function(String) diagnostic;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inherited = Surface.appearanceOf(context);
    try {
      final resolver = PresentationValueEnvironment.of(
        context,
        appearance: inherited,
      );
      final motion = resolver.motion(style.transition, scope);
      final source = style.backgroundColor;
      final fill = source == null ? null : resolver.resolve(source, scope);
      final background = Color.alphaBlend(
        fill ?? Colors.transparent,
        inherited.color,
      );
      final hasForeground = source != null || style.foregroundColor != null;

      Color foregroundFor(BuildContext context, Color displayed) {
        final foregroundSource = style.foregroundColor;
        return foregroundSource == null
            ? displayed.on(context)
            : PresentationValueEnvironment.of(
                context,
                appearance: inherited.copyWith(color: displayed),
              ).resolve(foregroundSource, scope);
      }

      final foreground = hasForeground
          ? foregroundFor(context, background)
          : inherited.foreground;
      final local = inherited.copyWith(
        color: background,
        foreground: foreground,
        secondaryForeground: hasForeground
            ? Color.alphaBlend(
                foreground.withValues(alpha: foreground.a * 0.7),
                background,
              )
            : inherited.secondaryForeground,
      );
      final shadows = [
        for (final shadow in style.shadows) _boxShadow(resolver, shadow, scope),
      ];
      if (style.shape == skir.PresentationContainerShape.sheet) {
        return PaperSheet(
          shadows: shadows,
          child: SurfaceContainer(
            duration: motion.duration,
            curve: motion.curve,
            decoration: BoxDecoration(color: fill),
            foregroundFor: hasForeground ? foregroundFor : null,
            child: SheetLight(child: SheetWords(child: child)),
          ),
        );
      }
      if (style.shape == skir.PresentationContainerShape.wash) {
        return ColorWash(
          color: fill ?? Colors.transparent,
          duration: motion.duration,
          child: SurfaceContainer(
            duration: motion.duration,
            curve: motion.curve,
            decoration: BoxDecoration(color: fill),
            foregroundFor: hasForeground ? foregroundFor : null,
            child: child,
          ),
        );
      }
      final outline = _outlineOf(context, style, scope, CardEnds.of(context));
      return SurfaceContainer(
        duration: motion.duration,
        curve: motion.curve,
        decoration: outline == null
            ? BoxDecoration(
                color: fill,
                border: _border(
                  context,
                  style.border,
                  scope,
                  appearance: local,
                ),
                // A line at one side only cannot have a radius, not even zero.
                borderRadius: switch (_radius(context, style.radius, scope)) {
                  BorderRadius.zero => null,
                  final radius => radius,
                },
                boxShadow: shadows,
              )
            : ShapeDecoration(
                color: fill,
                shape: outline.copyWith(
                  side: switch (style.border) {
                    skir.PresentationBorder_allWrapper(:final value) =>
                      _borderSide(context, value, scope, appearance: local),
                    _ => BorderSide.none,
                  },
                ),
                shadows: shadows,
              ),
        foregroundFor: hasForeground ? foregroundFor : null,
        child: outline == null
            ? child
            : CardEnds(flow: ResourceFlow.goesOn, child: child),
      );
    } on PresentationValueFailure catch (failure) {
      return diagnostic(failure.message);
    }
  }
}

/// The outline [style] gives itself, or null for a plain box.
///
/// Throws [PresentationValueFailure] when its shape is a part no type gives.
PresentationOutline? _outlineOf(
  BuildContext context,
  skir.ContainerLayout style,
  PortablePresentationScope scope,
  ResourceFlow flow,
) {
  final shape = scope.givenShape(style.shape);
  if (shape == null) return null;
  return PresentationOutline(
    shape: shape,
    radius: _radius(context, style.radius, scope)?.topLeft.x ?? 0,
    flow: flow,
  );
}

extension _PartShapes on PortablePresentationScope {
  /// What [shape] says about the top and bottom, or null when it says nothing.
  skir.PresentationShape? givenShape(skir.PresentationContainerShape shape) =>
      switch (shape) {
        skir.PresentationContainerShape_ownWrapper(:final value) => value,
        skir.PresentationContainerShape_partWrapper(:final value) => shapeOf(
          value,
        ),
        _ => null,
      };

  skir.PresentationShape shapeOf(skir.PresentationPartId key) {
    final owner = configuredSelection;
    final given = owner == null
        ? null
        : catalog?.partValue(
            owner,
            key,
            role ?? skir.PresentationRole.inspector,
          );
    if (given?.value case skir.PresentationPartValue_shapeWrapper(
      :final value,
    )) {
      return value;
    }
    throw PresentationValueFailure(
      given?.problem ?? "No type says what shape ${key.name} is",
    );
  }

  /// What the nearest type of the presented resource tells about it for [key].
  /// Both are null when it tells nothing.
  ({skir.DataValue? value, String? problem}) about(
    skir.PresentationPartId key,
  ) {
    const nothing = (value: null, problem: null);
    final owner = configuredSelection;
    if (owner == null) return nothing;
    final given = catalog?.partValue(owner, key, skir.PresentationRole.about);
    if (given == null) return nothing;
    if (given.problem case final problem?) {
      return (value: null, problem: problem);
    }
    return switch (given) {
      (
        value: skir.PresentationPartValue_expressionWrapper(:final value),
        :final material?,
        problem: _,
      ) =>
        switch (withMaterialContext(material).evaluate(value)) {
          PortableExpressionAvailable(:final value) => (
            value: value,
            problem: null,
          ),
          PortableExpressionFailed(:final message) => (
            value: null,
            problem: message,
          ),
          _ => nothing,
        },
      _ => nothing,
    };
  }
}

BoxShadow _boxShadow(
  PresentationValueEnvironment environment,
  skir.PresentationShadow shadow,
  PortablePresentationScope scope,
) {
  if (!shadow.blur.isFinite ||
      shadow.blur < 0 ||
      !shadow.spread.isFinite ||
      !shadow.offsetX.isFinite ||
      !shadow.offsetY.isFinite) {
    throw const PresentationValueFailure(
      "Shadow blur must be finite and nonnegative, with finite spread and offsets",
    );
  }
  return BoxShadow(
    color: environment.resolve(shadow.color, scope),
    blurRadius: shadow.blur,
    spreadRadius: shadow.spread,
    offset: Offset(shadow.offsetX, shadow.offsetY),
  );
}
