import "package:typewriter_panel/typewriter_panel.dart";

/// The progress a labeled button shows in place of its icon or label.
///
/// It takes the room of the button's icon, so a button with an icon keeps its
/// width, but draws only as tall as the label's text and grows with it.
class ButtonSpinner extends StatelessWidget {
  const ButtonSpinner({required this.color, super.key});

  final Color color;

  @override
  Widget build(BuildContext context) {
    // The button around the spinner publishes its icon size here.
    final room = IconTheme.of(context).size ?? 24;
    return SizedBox.square(
      dimension: room,
      child: Center(
        child: SizedBox.square(
          dimension: min(room, MediaQuery.textScalerOf(context).scale(14)),
          child: CircularProgressIndicator(
            semanticsLabel: "Loading",
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ),
    );
  }
}
