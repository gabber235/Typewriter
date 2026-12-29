import "package:typewriter_panel/typewriter_panel.dart";

part "selection.g.dart";

/// Owns the canonical ordered list of selected identifiers.
///
/// Selection is independent from keyboard focus. Focus identifies the item
/// receiving keyboard input, while this provider represents the items acted on
/// by the inspector and batch operations. Widgets mutate this state through
/// the methods below; resolved selectable objects are derived by [Selected].
@riverpod
class Selection extends _$Selection {
  var _picked = const PickedItems<SelectableIdentifier>();

  @override
  List<SelectableIdentifier> build() {
    _picked = const PickedItems();
    return _picked.items;
  }

  @override
  bool updateShouldNotify(
    List<SelectableIdentifier> previous,
    List<SelectableIdentifier> next,
  ) {
    return true;
  }

  void _pick(PickedItems<SelectableIdentifier> picked) {
    _picked = picked;
    state = picked.items;
  }

  /// Does what a click on [item] means with the keys that are held now: only
  /// that one, one more or less, or the range up to it in [order].
  ///
  /// A click on the only one that is selected lets it go again.
  ///
  /// Without an [order], as on a graph, nothing lies between two items. There
  /// both keys add or remove just that one, as on every canvas.
  void press(
    SelectableIdentifier item, {
    List<SelectableIdentifier> order = const [],
  }) {
    if (!_pressWithKeys(item, order)) selectOrRelease(item);
  }

  /// Does what a drag that begins on [item] means. It works as [press], but
  /// what is selected stays, since the drag goes on from there.
  void pressToDrag(
    SelectableIdentifier item, {
    List<SelectableIdentifier> order = const [],
  }) {
    if (!_pressWithKeys(item, order)) select(item);
  }

  bool _pressWithKeys(
    SelectableIdentifier item,
    List<SelectableIdentifier> order,
  ) {
    final one = HeldCommands.selectOne.isHeld;
    final range = HeldCommands.selectRange.isHeld;
    if (range && order.isNotEmpty) {
      reach(item, order: order, keep: one);
    } else if (one || range) {
      toggle(item);
    }
    return one || range;
  }

  /// Selects only [item], or nothing when it already is the only one.
  void selectOrRelease(SelectableIdentifier item) =>
      state.length == 1 && state.single == item ? toggle(item) : select(item);

  /// Selects only [item]. The next range starts there.
  void select(SelectableIdentifier item) => _pick(_picked.only(item));

  /// Adds [item] to the selection or takes it out. The next range starts there.
  void toggle(SelectableIdentifier item) => _pick(_picked.toggle(item));

  /// Lets the range end at [item]. See [PickedItems.reach].
  void reach(
    SelectableIdentifier item, {
    List<SelectableIdentifier> order = const [],
    bool keep = false,
  }) => _pick(_picked.reach(item, order, keep: keep));

  /// Selects exactly [items].
  void selectAll(List<SelectableIdentifier> items) => _pick(_picked.all(items));

  /// Selects what a box [touched], and with [HeldCommands.addWithBox] held also
  /// what was selected before.
  void takeBox(Iterable<SelectableIdentifier> touched) => selectAll(
    {if (HeldCommands.addWithBox.isHeld) ...state, ...touched}.toList(),
  );

  /// Removes [item] if it is currently selected.
  void unselect(SelectableIdentifier item) => unselectAll([item]);

  /// Removes every one of [items] from the current selection.
  void unselectAll(List<SelectableIdentifier> items) =>
      _pick(_picked.without(items.toSet()));

  /// Clears all selected identifiers without changing focus.
  void clear() => _pick(const PickedItems());
}

/// Whether [selectable] is in the canonical selection.
@riverpod
bool isSelected(Ref ref, SelectableIdentifier selectable) {
  return ref.watch(selectionProvider).contains(selectable);
}

/// Resolves the canonical identifier selection into current selectable objects.
///
/// This provider is the boundary between selection state and resource state.
/// It preserves the order of [selectionProvider], returns loading or error
/// state when any identifier cannot resolve, and publishes a complete list
/// only after every identifier has resolved.
@riverpod
class Selected extends _$Selected {
  @override
  AsyncValue<List<Selectable<SelectableIdentifier>>> build() {
    final ids = ref.watch(selectionProvider);

    final values = <Selectable>[];
    for (final id in ids) {
      final value = id.create(ref);
      if (value.mapUnready<List<Selectable<SelectableIdentifier>>>()
          case final v?) {
        return v;
      }
      values.add(value.requireValue);
    }
    return AsyncData(values);
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<Selectable<SelectableIdentifier>>> previous,
    AsyncValue<List<Selectable<SelectableIdentifier>>> next,
  ) {
    return !previous.matches(next, listEquals);
  }
}

/// Failure returned when a selected identifier no longer resolves to an item.
class SelectableNotFoundException implements Exception {
  SelectableNotFoundException(this.id);

  final SelectableIdentifier id;
}

/// What is selected, to hand to a part that does not know the selection itself.
ValueListenable<List<SelectableIdentifier>> useSelected(WidgetRef ref) {
  final selected = useValueNotifier(ref.read(selectionProvider));
  ref.listen(selectionProvider, (_, now) => selected.value = now);
  return selected;
}
