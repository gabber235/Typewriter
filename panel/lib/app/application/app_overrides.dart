import "package:typewriter_panel/typewriter_panel.dart";

/// Connects shared capabilities to the features that drive them.
///
/// bootstrap, the test kit's worlds and the end to end scenarios install the
/// same wiring, so tests run the production graph.
List<Override> appOverrides() => [
  navigationRouterProvider.overrideWith((ref) => ref.watch(appRouterProvider)),
  realmRoutesProvider.overrideWithValue(const RealmRouteTree()),
  interactionSuspendedProvider.overrideWith(
    (ref) => ref.watch(realmInteractionProvider).suspended,
  ),
  activeCommandModeProvider.overrideWith(
    (ref) => ref.watch(currentInteractionModeProvider).commandMode,
  ),
  dialogNavigatorKeyProvider.overrideWith(
    (ref) => ref.watch(navigationRouterProvider).navigatorKey,
  ),
  dialogShortcutsProvider.overrideWith(
    (ref) => ref.watch(selectionClearingShortcutsProvider),
  ),
];
