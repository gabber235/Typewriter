import "package:typewriter_panel/typewriter_panel.dart";

/// Puts the keyboard back in the list once what was selected there is gone,
/// such as after someone removed it.
///
/// It goes to the neighbour of what is gone, which is focused and not selected.
/// That only happens when the keyboard was on what is gone, or in the
/// [inspector] that closes with it. A person who went on with something else
/// stays there.
void useKeyboardAfterLoss(WidgetRef ref, FocusNode inspector) {
  final places = useRef(<SelectableIdentifier, Rect>{});
  final wasHere = useRef(false);
  ref.listen(inspectedSelectionProvider, (_, next) {
    if (next is AsyncData) wasHere.value = false;
    if (next.asError?.error case SelectableNotFoundException(:final id)) {
      final selected = List.of(ref.read(selectionProvider));
      // Several go one after the other. The row with the keyboard, and the last
      // place of all, may have left the screen before their turn comes.
      wasHere.value |=
          inspector.hasFocus ||
          selected.contains(SelectableScope.primaryFocusedId());
      places.value = {
        for (final item in selected)
          item: ?SelectableScope.placeOf(item) ?? places.value[item],
      };
      final place = places.value[id];
      final leaves =
          selected.length == 1 || SelectableScope.primaryFocusedId() == id;
      if (place == null || !wasHere.value || !leaves) return;
      // Its row only leaves once the list built without it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        SelectableScope.focusNearest(
          place,
          except: selected,
          outside: inspector,
        );
      });
    }
  });
}
