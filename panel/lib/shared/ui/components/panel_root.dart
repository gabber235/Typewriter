import "package:typewriter_panel/typewriter_panel.dart";

/// Marks where the panel begins.
///
/// Another app may hold the panel, as Widgetbook does, and its navigator knows
/// neither the panel's theme nor its texts. What opens over the whole panel
/// uses [navigatorOf], which never leaves it.
class PanelRoot extends StatelessWidget {
  const PanelRoot({required this.child, super.key});

  final Widget child;

  /// The outermost navigator of the panel around [context], which may itself
  /// sit above that navigator, as a shortcut for every page does.
  static NavigatorState navigatorOf(BuildContext context) {
    BuildContext? root;
    context.visitAncestorElements((element) {
      if (element.widget is PanelRoot) root = element;
      return root == null;
    });

    NavigatorState? navigator;
    void find(Element element) {
      if (navigator != null) return;
      if (element case StatefulElement(:final NavigatorState state)) {
        navigator = state;
      } else {
        element.visitChildElements(find);
      }
    }

    root?.visitChildElements(find);
    return navigator ?? Navigator.of(context, rootNavigator: true);
  }

  @override
  Widget build(BuildContext context) => child;
}
