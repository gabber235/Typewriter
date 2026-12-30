import "package:typewriter_panel/typewriter_panel.dart";

/// Theme and responsive layout queries bound to a widget context.
extension BuildContextX on BuildContext {
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
}

/// Named responsive breakpoints configured by the panel application.
enum Breakpoint {
  tablet("TABLET");

  const Breakpoint(this.name);

  final String name;
}

/// Selects layout behavior from the nearest responsive framework scope.
extension ResponsiveBreakpointsX on BuildContext {
  bool get isMobile => ResponsiveBreakpoints.of(this).isMobile;
  bool get isTablet => ResponsiveBreakpoints.of(this).isTablet;
  bool get isDesktop => ResponsiveBreakpoints.of(this).isDesktop;

  bool isSmallerThanOrEqualTo(Breakpoint breakpoint) {
    return ResponsiveBreakpoints.of(this).smallerOrEqualTo(breakpoint.name);
  }

  /// Selects the value for this context's breakpoint.
  ///
  /// Missing larger breakpoint values fall back toward [mobile].
  T responsive<T>({required T mobile, T? tablet, T? desktop}) {
    if (isMobile) {
      return mobile;
    } else if (isTablet) {
      return tablet ?? mobile;
    } else if (isDesktop) {
      return desktop ?? tablet ?? mobile;
    }
    return desktop ?? tablet ?? mobile;
  }
}
