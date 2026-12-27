import "package:material_ui/material_ui.dart" as material show showDialog;
import "package:typewriter_panel/typewriter_panel.dart";

/// Shows a dialog with Typewriter's provider, responsive, and keyboard context.
///
/// The dialog covers the whole panel and never leaves it, see [PanelRoot].
/// Its builder can access the existing Riverpod container and the panel's
/// global shortcuts. The returned future carries the route result, or null
/// when no result was supplied.
Future<T?> showAdvancedDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) {
  // Read once: the dialog outlives [context] while it closes, such as when
  // the dialog's action removed the resource it was opened from.
  final container = ProviderScope.containerOf(context);
  final host = PanelRoot.navigatorOf(context).context;
  final themes = InheritedTheme.capture(from: context, to: host);
  return material.showDialog<T>(
    context: host,
    builder: (ctx) => UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, child) {
          return Shortcuts(
            shortcuts: flutterShortcuts(ref.watch(keyBindingsProvider)),
            child: GlobalModeShortcut(
              child: ManagedActionSet(
                shortcuts: ref.watch(dialogShortcutsProvider),
                child: Responsive(
                  child: themes.wrap(Builder(builder: builder)),
                ),
              ),
            ),
          );
        },
      ),
    ),
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: false,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    traversalEdgeBehavior: traversalEdgeBehavior,
    fullscreenDialog: fullscreenDialog,
    requestFocus: requestFocus,
    animationStyle: animationStyle,
  );
}
