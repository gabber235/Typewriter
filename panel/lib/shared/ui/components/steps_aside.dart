import "package:typewriter_panel/typewriter_panel.dart";

/// Tells what floats over a page whether a person carries something across it.
class Carrying extends InheritedWidget {
  const Carrying({
    required this.carries,
    required super.child,
    this.pointer,
    this.aside,
    super.key,
  });

  final bool carries;

  /// Where the pointer is, for what moves along with it.
  final ValueListenable<Offset?>? pointer;

  /// How far what shows is from where the hand has it, asked when it counts.
  final ValueGetter<Offset>? aside;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Carrying>()?.carries ?? false;

  static ValueListenable<Offset?>? pointerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Carrying>()?.pointer;

  static ValueGetter<Offset>? asideOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Carrying>()?.aside;

  @override
  bool updateShouldNotify(Carrying old) =>
      carries != old.carries || pointer != old.pointer;
}

/// Something that floats over a page. It steps back while a person is
/// [Carrying] something, and lets that through to the page under it.
class StepsAside extends StatelessWidget {
  const StepsAside({required this.child, super.key});

  /// How much of it still shows meanwhile.
  static const shade = 0.25;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final aside = Carrying.of(context);
    return IgnorePointer(
      ignoring: aside,
      child: AnimatedOpacity(
        opacity: aside ? shade : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }
}
