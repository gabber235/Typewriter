import "package:typewriter_panel/typewriter_panel.dart";

/// Installs the interaction infrastructure required by the panel shell.
///
/// This wrapper owns no application state. It composes the shared selection,
/// cursor, pane navigation, action, shortcut, and loading effect layers around
/// [child]. Keep it above route content so those capabilities span route
/// changes and can coordinate across otherwise separate widgets.
class AppRequiredWidgets extends HookWidget {
  const AppRequiredWidgets({required this.child, super.key});

  /// Route content that receives the shell capabilities.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    useDisableContextMenu();
    return RealmNavigationBoundary(
      child: SelectionOperationsRoot(
        source: const AuthoringSelectionOperations(
          RegisteredSelectionOperations([
            ...coreSelectionOperations,
            ...peopleOperations,
          ]),
        ),
        child: GlobalCursorController(
          child: GlobalPaneNavigator(
            child: GlobalActionsManager(
              child: GlobalModeShortcut(
                child: ShortcutOverviewKey(
                  child: GlobalOperationShortcuts(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the overview of all keyboard shortcuts with its key, on any page.
class ShortcutOverviewKey extends ConsumerWidget {
  const ShortcutOverviewKey({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shortcuts = [
      ActionShortcut(
        command: GeneralCommands.showShortcuts,
        label: "All shortcuts",
        priority: -11,
        onInvoke: (ref) {
          // This sits above the navigator, which a dialog needs.
          final page = ref.read(appRouterProvider).navigatorKey.currentContext;
          if (page != null) unawaited(showKeyboardShortcuts(page));
        },
      ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: shortcuts,
      child: ActionSet(shortcuts: shortcuts, child: child),
    );
  }
}
