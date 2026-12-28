import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// Which part of something stands while a front of light crosses its place.
enum LightSide {
  /// What the front brings. It stands where the front has been.
  behind,

  /// What the front takes. It stands where the front has not been yet.
  ahead,
}

/// Lets a front of light bring [child] or take it away, the same way the light
/// of a [Shimmer] runs.
///
/// Two of these on one place, with opposite sides and presences that add up to
/// 1, turn one thing into the other without ever showing both. It only paints,
/// so a large page is neither built nor laid out for it.
class LightSweep extends SingleChildRenderObjectWidget {
  const LightSweep({
    required this.presence,
    required this.side,
    required super.child,
    this.least = 0,
    super.key,
  });

  /// How much of [child] stands, from 0 to 1.
  final Animation<double> presence;
  final LightSide side;

  /// How much [child] shows where it does not stand yet, from 0 to 1.
  final double least;

  /// How far the front is on its way while [presence] of something stands on
  /// [side] of it.
  static double wayOf(double presence, LightSide side) => _pace.transform(
    clampDouble(side == LightSide.behind ? presence : 1 - presence, 0, 1),
  );

  /// It leaves at once and comes to rest.
  static const _pace = Cubic(0.3, 0.25, 0.3, 1);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLightSweep(
    presence: presence,
    side: side,
    least: least,
    even: MediaQuery.disableAnimationsOf(context),
    solid: Theme.of(context).colorScheme.surface,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLightSweep).look(
        presence: presence,
        side: side,
        least: least,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
      );
}

/// A [LightSweep] for a sliver. The front crosses all that is left of the
/// screen, however short the sliver is.
class SliverLightSweep extends SingleChildRenderObjectWidget {
  const SliverLightSweep({
    required this.presence,
    required this.side,
    required Widget sliver,
    super.key,
  }) : super(child: sliver);

  final Animation<double> presence;
  final LightSide side;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverLightSweep(
        presence: presence,
        side: side,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSliverLightSweep).look(
        presence: presence,
        side: side,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
      );
}

mixin _Swept on RenderObject {
  late Animation<double> _presence;
  late LightSide _side;
  double _least = 0;
  late bool _even;
  late Color _solid;

  void look({
    required Animation<double> presence,
    required LightSide side,
    required bool even,
    required Color solid,
    double least = 0,
  }) {
    _solid = solid;
    _least = least;
    if (_presence != presence) {
      if (attached) {
        _presence.removeListener(_moved);
        presence.addListener(_moved);
      }
      _presence = presence;
    } else if (_side == side && _even == even) {
      return;
    }
    _side = side;
    _even = even;
    _moved();
  }

  bool _composited = false;

  void _moved() {
    final value = _presence.value;
    final composited = (value > 0 || _least > 0) && value < 1;
    if (_composited != composited) {
      _composited = composited;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _presence.addListener(_moved);
    _moved();
  }

  @override
  void detach() {
    _presence.removeListener(_moved);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => _composited;

  /// Shadows and focus rings reach a little out of the place.
  static const _around = 64.0;

  void sweep(
    PaintingContext context,
    Offset offset,
    Size region,
    PaintingContextCallback paint,
  ) {
    final presence = _presence.value;
    if (presence <= 0 && _least == 0) {
      layer = null;
      return;
    }
    if (presence >= 1) {
      layer = null;
      return paint(context, offset);
    }
    if (_even) {
      layer = context.pushOpacity(
        offset,
        (ui.lerpDouble(_least, 1, presence)! * 255).round(),
        paint,
        oldLayer: switch (layer) {
          final OpacityLayer before => before,
          _ => null,
        },
      );
      return;
    }
    final mask = (offset & region).inflate(_around);
    final front = ShimmerLight.frontOver(
      const Offset(_around, _around) & region,
      LightSweep.wayOf(presence, _side),
    );
    // Only how opaque they are matters.
    final there = _solid;
    final gone = _solid.withValues(alpha: _least);
    final (first, last) = switch (_side) {
      LightSide.behind => (there, gone),
      LightSide.ahead => (gone, there),
    };
    final swept = switch (layer) {
      final ShaderMaskLayer before => before,
      _ => ShaderMaskLayer(),
    };
    context.pushLayer(
      layer = swept
        ..shader = ui.Gradient.linear(front.from, front.to, [first, last])
        ..maskRect = mask
        ..blendMode = BlendMode.dstIn,
      paint,
      offset,
    );
  }
}

class _RenderLightSweep extends RenderProxyBox with _Swept {
  _RenderLightSweep({
    required Animation<double> presence,
    required LightSide side,
    required double least,
    required bool even,
    required Color solid,
  }) {
    _solid = solid;
    _presence = presence;
    _side = side;
    _least = least;
    _even = even;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      sweep(context, offset, size, super.paint);
}

class _RenderSliverLightSweep extends RenderProxySliver with _Swept {
  _RenderSliverLightSweep({
    required Animation<double> presence,
    required LightSide side,
    required bool even,
    required Color solid,
  }) {
    _solid = solid;
    _presence = presence;
    _side = side;
    _even = even;
  }

  @override
  void paint(PaintingContext context, Offset offset) => sweep(
    context,
    offset,
    Size(constraints.crossAxisExtent, constraints.remainingPaintExtent),
    super.paint,
  );
}
