import "package:typewriter_panel/typewriter_panel.dart";

/// Builds an item while it is being removed from an animated list.
typedef AnimatedListRemovedItemBuilder<T> = Widget Function(
  BuildContext context,
  T item,
  Animation<double> animation,
);

/// Builds an item while it is being removed from an animated table.
typedef AnimatedTableRemovedItemBuilder<T> = TableRow Function(
  BuildContext context,
  T item,
  Animation<double> animation,
);

/// The key and synchronized item snapshot managed by an animated collection hook.
///
/// The hook owns the snapshot used to bridge the caller's data and Flutter's
/// index based animated collection. Assign [key] to the matching collection,
/// use [items] for its initial item count and builder, and do not mutate the
/// returned list. Structural changes animate by identity; payload changes for
/// an existing identity replace the snapshot without a structural animation.
/// Items that change places glide there.
class AnimatedListHookResult<T, S extends State<StatefulWidget>> {
  const AnimatedListHookResult({required this.key, required this.items});

  /// The key to assign to the matching animated list or grid widget.
  final GlobalKey<S> key;

  /// An unmodifiable snapshot for the widget builder and initial item count.
  ///
  /// Its order matches the collection state after the latest build. The
  /// snapshot is replaced when the input changes, so keep using the latest
  /// hook result during the build that owns the collection.
  final List<T> items;
}

/// Synchronizes [items] with an [AnimatedTable].
///
/// The returned key must be assigned to that table and the returned snapshot
/// must supply its initial count and row builder. [identity] must return a
/// stable, unique value for every item. Reordering follows
/// [AnimatedListHookResult]; insertion and removal use the configured durations.
AnimatedListHookResult<T, AnimatedTableState> useAnimatedTable<T>({
  required List<T> items,
  required Object Function(T item) identity,
  required AnimatedTableRemovedItemBuilder<T> removedItemBuilder,
  Duration insertDuration = RowTransition.arrival,
  Duration removeDuration = RowTransition.departure,
  String? debugLabel,
}) {
  return use(
    _AnimatedListHook<T, AnimatedTableState, TableRow>(
      items: items,
      identity: identity,
      removedItemBuilder: removedItemBuilder,
      insertDuration: insertDuration,
      removeDuration: removeDuration,
      debugLabel: debugLabel,
      insertItem: (state, index, duration) {
        state.insertItem(index, duration: duration);
      },
      removeItem: (state, index, builder, duration) {
        state.removeItem(index, builder, duration: duration);
      },
      reorder: (state, order, duration) =>
          state.reorderItems(order, duration: duration),
    ),
  );
}

/// Synchronizes [items] with an [SliverAnimatedRows].
///
/// The returned key must be assigned to that sliver and the returned snapshot
/// must supply its initial count and item builder. [identity] must return a
/// stable, unique value for every item. Reordering follows
/// [AnimatedListHookResult]; insertion and removal use the configured durations.
AnimatedListHookResult<T, SliverAnimatedRowsState> useSliverAnimatedList<T>({
  required List<T> items,
  required Object Function(T item) identity,
  required AnimatedListRemovedItemBuilder<T> removedItemBuilder,
  Duration insertDuration = RowTransition.arrival,
  Duration removeDuration = RowTransition.departure,
  String? debugLabel,
}) {
  return use(
    _AnimatedListHook<T, SliverAnimatedRowsState, Widget>(
      items: items,
      identity: identity,
      removedItemBuilder: removedItemBuilder,
      insertDuration: insertDuration,
      removeDuration: removeDuration,
      debugLabel: debugLabel,
      insertItem: (state, index, duration) {
        state.insertItem(index, duration: duration);
      },
      removeItem: (state, index, builder, duration) {
        state.removeItem(index, builder, duration: duration);
      },
      reorder: (state, order, duration) =>
          state.reorderItems(order, duration: duration),
    ),
  );
}

typedef _InsertItem<S extends State<StatefulWidget>> = void Function(
  S state,
  int index,
  Duration duration,
);

typedef _RemovedItemBuilder<R> = R Function(
  BuildContext context,
  Animation<double> animation,
);

typedef _RemoveItem<S extends State<StatefulWidget>, R> = void Function(
  S state,
  int index,
  _RemovedItemBuilder<R> builder,
  Duration duration,
);

class _AnimatedListHook<T, S extends State<StatefulWidget>, R>
    extends Hook<AnimatedListHookResult<T, S>> {
  const _AnimatedListHook({
    required this.reorder,
    required this.items,
    required this.identity,
    required this.removedItemBuilder,
    required this.insertDuration,
    required this.removeDuration,
    required this.insertItem,
    required this.removeItem,
    this.debugLabel,
  });

  final List<T> items;
  final Object Function(T item) identity;
  final R Function(BuildContext, T, Animation<double>) removedItemBuilder;
  final Duration insertDuration;
  final Duration removeDuration;
  final _InsertItem<S> insertItem;
  final _RemoveItem<S, R> removeItem;
  final void Function(S state, List<int> order, Duration duration) reorder;
  final String? debugLabel;

  @override
  _AnimatedListHookState<T, S, R> createState() =>
      _AnimatedListHookState<T, S, R>();
}

class _AnimatedListHookState<T, S extends State<StatefulWidget>, R>
    extends
        HookState<AnimatedListHookResult<T, S>, _AnimatedListHook<T, S, R>> {
  late final GlobalKey<S> _key;
  late List<T> _items;
  late List<Object> _identities;

  @override
  void initHook() {
    super.initHook();
    final snapshot = _snapshot(hook.items, hook.identity);
    _validateUnique(snapshot.identities);
    _key = GlobalKey<S>(debugLabel: hook.debugLabel);
    _items = snapshot.items;
    _identities = snapshot.identities;
  }

  @override
  void didUpdateHook(_AnimatedListHook<T, S, R> oldHook) {
    super.didUpdateHook(oldHook);
    _synchronize();
  }

  void _synchronize() {
    final next = _snapshot(hook.items, hook.identity);
    _validateUnique(next.identities);

    final state = _key.currentState;
    if (state == null) {
      _items = next.items;
      _identities = next.identities;
      return;
    }

    final wanted = next.identities.toSet();
    final removedItemBuilder = hook.removedItemBuilder;

    for (var index = _items.length - 1; index >= 0; index--) {
      if (wanted.contains(_identities[index])) continue;

      final removedItem = _items.removeAt(index);
      _identities.removeAt(index);
      hook.removeItem(state, index, (context, animation) {
        return removedItemBuilder(context, removedItem, animation);
      }, hook.removeDuration);
    }

    final places = {
      for (final (index, identity) in _identities.indexed) identity: index,
    };
    final order = [for (final identity in next.identities) ?places[identity]];
    if (!order.isSorted((a, b) => a.compareTo(b))) {
      hook.reorder(
        state,
        order,
        hook.insertDuration == Duration.zero
            ? Duration.zero
            : RowTransition.move,
      );
    }

    for (final (index, identity) in next.identities.indexed) {
      if (places.containsKey(identity)) continue;
      hook.insertItem(state, index, hook.insertDuration);
    }

    _items = next.items;
    _identities = next.identities;
    assert(_items.length == _identities.length);
  }

  @override
  AnimatedListHookResult<T, S> build(BuildContext context) {
    return AnimatedListHookResult(key: _key, items: List.unmodifiable(_items));
  }

  @override
  String get debugLabel => "useAnimatedList";
}

({List<T> items, List<Object> identities}) _snapshot<T>(
  List<T> source,
  Object Function(T item) identity,
) {
  final items = List<T>.of(source);
  return (items: items, identities: items.map(identity).toList());
}

void _validateUnique(List<Object> identities) {
  final seen = <Object>{};
  for (final identity in identities) {
    if (seen.add(identity)) continue;
    throw ArgumentError.value(
      identity,
      "items",
      "Animated list item identities must be unique",
    );
  }
}
