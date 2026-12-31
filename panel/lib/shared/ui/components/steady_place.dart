import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps what is on screen in its place while [child], the content of a scroll
/// area, gets shorter.
///
/// A scroll area that is scrolled down moves along with the end of its content,
/// so a control that takes away what is below it would slide from under the
/// pointer. After [hold] the content keeps the room it needs to stay where it
/// is. Scrolling back up gives that room away again.
class SteadyPlace extends StatefulWidget {
  const SteadyPlace({required this.subject, required this.child, super.key});

  /// What [child] shows. Another subject starts without any room kept.
  final Object? subject;
  final Widget child;

  /// Keeps everything in the scroll area around [context] where it is now, for
  /// a control that is about to change what stands below it. It does nothing
  /// outside of a [SteadyPlace].
  static void hold(BuildContext context) =>
      context.findAncestorStateOfType<_SteadyPlaceState>()?._hold();

  @override
  State<SteadyPlace> createState() => _SteadyPlaceState();
}

class _SteadyPlaceState extends State<SteadyPlace> {
  double _least = 0;
  ScrollPosition? _position;

  /// The height at which the scroll area ends exactly where it is scrolled to.
  double? get _needed {
    final position = Scrollable.maybeOf(context)?.position;
    final height = context.size?.height;
    if (position == null || height == null || !position.hasContentDimensions) {
      return null;
    }
    return max(0, height - (position.maxScrollExtent - position.pixels));
  }

  void _hold() {
    final needed = _needed;
    if (needed == null) return;
    _release();
    _position = Scrollable.of(context).position..addListener(_scrolled);
    setState(() => _least = needed);
  }

  void _scrolled() {
    final needed = _needed;
    if (needed != null && needed < _least) setState(() => _least = needed);
  }

  void _release() {
    _position?.removeListener(_scrolled);
    _position = null;
    _least = 0;
  }

  @override
  void didUpdateWidget(SteadyPlace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject != widget.subject) _release();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: _least),
    child: Align(alignment: AlignmentDirectional.topStart, child: widget.child),
  );
}
