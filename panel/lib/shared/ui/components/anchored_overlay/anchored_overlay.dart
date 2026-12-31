import "package:typewriter_panel/typewriter_panel.dart";

export "anchored_overlay_config.dart";
export "anchored_overlay_positioned.dart";
export "placement_engine.dart";

/// Renders an overlay whose position and size are resolved from its child anchor.
///
/// The overlay is shown after layout when [visible] is true, and [Grows] out of
/// [child]. Placement starts at
/// [AnchoredOverlayConfig.preferredSide], then flips, shifts, and resizes to stay
/// inside the overlay.
class AnchoredOverlayPortal extends StatefulWidget {
  const AnchoredOverlayPortal({
    required this.visible,
    required this.child,
    required this.overlayBuilder,
    this.config = const AnchoredOverlayConfig(),
    super.key,
  });

  final bool visible;
  final Widget child;
  final Widget Function(BuildContext context, Size anchorSize) overlayBuilder;
  final AnchoredOverlayConfig config;

  @override
  State<AnchoredOverlayPortal> createState() => _AnchoredOverlayPortalState();
}

class _AnchoredOverlayPortalState extends State<AnchoredOverlayPortal>
    with SingleTickerProviderStateMixin {
  late final _presence = Grows.clock(this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _controller.hide();
    });

  /// What it showed last, which stays as it was while it leaves.
  Widget? _shown;
  final OverlayPortalController _controller = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncVisibility();
      }
    });
  }

  @override
  void didUpdateWidget(covariant AnchoredOverlayPortal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _syncVisibility();
        }
      });
    }
  }

  void _syncVisibility() {
    if (widget.visible) {
      if (!_controller.isShowing) _controller.show();
      unawaited(_presence.forward());
    } else if (_controller.isShowing) {
      unawaited(_presence.reverse());
    }
  }

  @override
  void dispose() {
    _presence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _controller,
      child: widget.child,
      overlayChildBuilder: (context, layoutInfo) {
        final anchorRect = MatrixUtils.transformRect(
          layoutInfo.childPaintTransform,
          Offset.zero & layoutInfo.childSize,
        );

        final leaving = !widget.visible;
        final shown = leaving
            ? _shown ?? const SizedBox.shrink()
            : widget.overlayBuilder(context, layoutInfo.childSize);
        _shown = shown;
        return AnchoredOverlayPositioned(
          anchorRect: anchorRect,
          overlaySize: layoutInfo.overlaySize,
          boundaryRect: Offset.zero & layoutInfo.overlaySize,
          config: widget.config,
          child: IgnorePointer(
            ignoring: leaving,
            child: ExcludeSemantics(
              excluding: leaving,
              child: ExcludeFocus(
                excluding: leaving,
                child: Grows(
                  presence: _presence,
                  from: () => Grows.placeOf(this.context),
                  child: shown,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
