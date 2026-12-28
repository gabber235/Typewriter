part of "query_bar.dart";

List<ActionShortcut> _useQueryBarShortcuts({
  required bool popupSuggestionsVisible,
  required FocusNode focusNode,
  required int? cursorOffset,
  required VoidCallback acceptSuggestion,
  required VoidCallback selectPreviousSuggestion,
  required VoidCallback selectNextSuggestion,
  required VoidCallback dismissSuggestions,
}) {
  return useMemoized(
    () => [
      if (popupSuggestionsVisible) ...[
        ActionShortcut(
          command: SearchCommands.useResult,
          label: "Accept suggestion",
          priority: 2000,
          onInvoke: (_) => acceptSuggestion(),
        ),
        ActionShortcut.direction(
          command: SearchCommands.highlightResult,
          label: "Switch suggestions",
          priority: 1999,
          onDirection: (_, direction) => switch (direction) {
            TraversalDirection.up => selectPreviousSuggestion(),
            TraversalDirection.down => selectNextSuggestion(),
            _ => null,
          },
        ),
        ActionShortcut(
          command: NavigationCommands.previous,
          show: false,
          priority: -1,
          onInvoke: (_) => selectPreviousSuggestion(),
        ),
        ActionShortcut(
          command: NavigationCommands.next,
          show: false,
          priority: -1,
          onInvoke: (_) => selectNextSuggestion(),
        ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Dismiss suggestions",
          priority: 1998,
          onInvoke: (_) => dismissSuggestions(),
        ),
      ],
    ],
    [popupSuggestionsVisible, focusNode.hasPrimaryFocus, cursorOffset],
  );
}
