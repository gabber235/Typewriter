import "package:typewriter_panel/typewriter_panel.dart";

/// A plate in the color of a kind, such as the top of an inspector. Whatever
/// stands on it, from text to buttons and fields, is readable there by itself.
class AccentPlate extends HookWidget {
  const AccentPlate({required this.accent, required this.child, super.key});

  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = AccentGround.of(context, accent);
    final outside = OutsidePlate.themeOf(context);
    final dark = useMemoized(() => buildTheme(Brightness.dark));
    final theme = useMemoized(
      () => dark.copyWith(
        extensions: {
          ...dark.extensions.values,
          dark.extension<TypewriterColors>()!.copyWith(
            surface: look.ground,
            contentPrimary: look.content,
            contentSecondary: look.contentSecondary,
            focusRing: look.content,
          ),
        },
      ),
      [dark, look.ground],
    );
    return _OutsidePlate(
      theme: outside,
      child: AnimatedContainer(
        duration: context.motion(const Duration(milliseconds: 200)),
        color: look.ground,
        child: Theme(
          data: theme,
          child: Surface(
            color: look.ground,
            foreground: look.content,
            secondaryForeground: look.contentSecondary,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Brings back the colors of the page for what opens from an [AccentPlate] but
/// does not lie on it, such as a menu.
class OutsidePlate extends StatelessWidget {
  const OutsidePlate({required this.child, super.key});

  final Widget child;

  /// Whether [context] lies on an [AccentPlate].
  static bool isOnPlate(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OutsidePlate>()?.theme !=
      null;

  /// The theme of the page around the plate, or the one that is there when
  /// there is no plate.
  static ThemeData themeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OutsidePlate>()?.theme ??
      Theme.of(context);

  @override
  Widget build(BuildContext context) {
    final theme = context
        .dependOnInheritedWidgetOfExactType<_OutsidePlate>()
        ?.theme;
    return _OutsidePlate(
      theme: null,
      child: theme == null ? child : Theme(data: theme, child: child),
    );
  }
}

class _OutsidePlate extends InheritedWidget {
  const _OutsidePlate({required this.theme, required super.child});

  /// Null for what does not lie on a plate.
  final ThemeData? theme;

  @override
  bool updateShouldNotify(_OutsidePlate oldWidget) => theme != oldWidget.theme;
}
