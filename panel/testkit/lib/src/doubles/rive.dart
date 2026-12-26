import "package:typewriter_panel/typewriter_panel.dart";

/// The Rive renderer of a test world.
///
/// Tests run without the native Rive library, so every Rive asset renders as
/// an empty box as large as the animation, or as it looks in [state].
final class FakeRive {
  const FakeRive([this.state]);

  /// The state every asset stays in, such as [RiveLoading] or [RiveFailed].
  final RiveState? state;

  /// Replaces the Rive runtime renderer.
  Override get override =>
      riveRendererProvider.overrideWithValue(_StillRive(state));
}

final class _StillRive implements RiveRenderer {
  const _StillRive(this.state);

  final RiveState? state;

  @override
  Widget render(RiveAsset asset) =>
      state?.call() ??
      const LimitedBox(maxWidth: 0, maxHeight: 0, child: SizedBox.expand());
}
