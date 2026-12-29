import "package:typewriter_panel/typewriter_panel.dart";

/// The colors of a message that says something is wrong: warm all over, so it
/// is known before it is read.
@immutable
final class ProblemGround {
  factory ProblemGround.of(BuildContext context, {required bool severe}) {
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    return switch ((severe, dark)) {
      (true, true) => const ProblemGround._(
        Color(0xff5a1f27),
        Color(0xffffdcdc),
      ),
      (true, false) => const ProblemGround._(
        Color(0xffffdfdf),
        Color(0xff6e1420),
      ),
      (false, true) => const ProblemGround._(
        Color(0xff52370f),
        Color(0xffffe9c8),
      ),
      (false, false) => const ProblemGround._(
        Color(0xffffe9c2),
        Color(0xff5f3a00),
      ),
    };
  }
  const ProblemGround._(this.color, this.content);

  final Color color;
  final Color content;
}
