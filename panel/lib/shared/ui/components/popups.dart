import "package:typewriter_panel/typewriter_panel.dart";

/// Shows a dialog with Typewriter's provider, responsive, and keyboard context.
///
/// [ItemCommands.mainAction] presses its solid button, see [DialogMainAction].
/// The dialog covers the whole panel and never leaves it, see [PanelRoot]. It
/// [Grows] out of [context].
/// Its builder can access the existing Riverpod container and the panel's
/// global shortcuts. The returned future carries the route result, or null
/// when no result was supplied.
Future<T?> showAdvancedDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
}) {
  // Read once: the dialog outlives [context] while it closes, such as when
  // the dialog's action removed the resource it was opened from.
  final container = ProviderScope.containerOf(context);
  final host = PanelRoot.navigatorOf(context).context;
  final themes = InheritedTheme.capture(from: context, to: host);
  final route = GrowingRoute<T>(
    from: Grows.placeOf(context),
    builder: (_) => UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, child) {
          return Shortcuts(
            shortcuts: flutterShortcuts(ref.watch(keyBindingsProvider)),
            child: GlobalModeShortcut(
              child: DialogMainAction(
                child: Responsive(
                  child: SafeArea(
                    child: themes.wrap(Builder(builder: builder)),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor ?? dialogBarrierColorOf(context),
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
  );
  return Navigator.of(host).push(route);
}

/// What lies between the page and a dialog.
Color dialogBarrierColorOf(BuildContext context) =>
    DialogTheme.of(context).barrierColor ??
    Theme.of(context).dialogTheme.barrierColor ??
    context.colors.scrim.withValues(alpha: 0.54);
