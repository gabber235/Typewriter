import "package:typewriter_panel/typewriter_panel.dart";

/// Tells the outermost container with a shape below it which ends it gets.
///
/// The lines on a page decide them, so a card never says anything about them.
class CardEnds extends InheritedWidget {
  const CardEnds({required this.flow, required super.child, super.key});

  final ResourceFlow flow;

  static ResourceFlow of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardEnds>()?.flow ??
      ResourceFlow.goesOn;

  @override
  bool updateShouldNotify(CardEnds oldWidget) => flow != oldWidget.flow;
}
