import "package:typewriter_panel/typewriter_panel.dart";

/// Sets one normalized part of a color, such as its hue, along the colors it
/// gives.
class ColorChannelSlider extends StatelessWidget {
  const ColorChannelSlider({
    required this.label,
    required this.value,
    required this.gradient,
    required this.onChanged,
    this.divisions = 100,
    this.checkerboard = false,
    this.enabled = true,
    super.key,
  }) : assert(value >= 0 && value <= 1),
       assert(divisions > 0);

  final String label;
  final double value;
  final Gradient gradient;
  final ValueChanged<double> onChanged;
  final int divisions;

  /// Whether what lies below a see through color shows.
  final bool checkerboard;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Slider(
    semanticLabel: label,
    value: value,
    range: SliderRange(0, 1, divisions: divisions),
    look: SliderLook(
      showTicks: false,
      thickness: 12,
      gradient: gradient,
      checkered: checkerboard,
    ),
    display: (value) => "${(value * divisions).round()}",
    typedUnit: 1 / divisions,
    onChanged: enabled ? onChanged : null,
  );
}
