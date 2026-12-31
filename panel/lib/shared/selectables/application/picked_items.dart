import "package:typewriter_panel/typewriter_panel.dart";

/// What a person picked from a list, and how the next click or key changes it.
///
/// It works as in the lists of files people know. A range goes from the
/// [anchor], which is the item picked last by itself, to where the person is
/// now. Reaching elsewhere replaces that range and keeps what was added one by
/// one. This holds no keys and no widgets: the panel's selection and the search
/// results both use it.
@immutable
class PickedItems<T extends Object> {
  const PickedItems() : this._(const [], null, const []);

  const PickedItems._(this.items, this.anchor, this._range);

  /// In the order in which they were picked.
  final List<T> items;

  /// Where a range starts. It may be an item that was just taken out.
  final T? anchor;

  /// The range that the next [reach] replaces, from the [anchor] on.
  final List<T> _range;

  /// Only [item].
  PickedItems<T> only(T item) => PickedItems._([item], item, [item]);

  /// Adds [item], or takes it out, and leaves the others.
  PickedItems<T> toggle(T item) => items.contains(item)
      ? PickedItems._([...items]..remove(item), item, const [])
      : PickedItems._([...items, item], item, [item]);

  /// Everything from the [anchor] to [item] in [order]. With [keep], the range
  /// from before stays as well.
  ///
  /// A canvas has no order, so [order] is empty. There a range is the way a
  /// person went, and going back over it takes the last ones out again.
  PickedItems<T> reach(T item, List<T> order, {bool keep = false}) {
    final range = _rangeTo(item, order);
    final others = keep
        ? items
        : items.whereNot(_range.toSet().contains).toList();
    final before = others.toSet();
    return PickedItems._(
      List.unmodifiable([...others, ...range.whereNot(before.contains)]),
      range.first,
      range,
    );
  }

  List<T> _rangeTo(T item, List<T> order) {
    final anchor = this.anchor;
    if (anchor == null) return [item];
    if (order.isEmpty) {
      final way = _range.isEmpty ? [anchor] : _range;
      final been = way.indexOf(item);
      return been < 0 ? [...way, item] : way.sublist(0, been + 1);
    }
    final (from, to) = (order.indexOf(anchor), order.indexOf(item));
    if (from < 0 || to < 0) return [item];
    return from <= to
        ? order.sublist(from, to + 1)
        : order.sublist(to, from + 1).reversed.toList();
  }

  /// Exactly [picked].
  PickedItems<T> all(Iterable<T> picked) {
    final items = List<T>.unmodifiable(picked);
    return PickedItems._(
      items,
      items.contains(anchor) ? anchor : items.firstOrNull,
      items,
    );
  }

  /// Without those that are [gone]. A range goes on from what is left of it.
  PickedItems<T> without(Set<T> gone) {
    final range = _range.whereNot(gone.contains).toList();
    return PickedItems._(
      items.whereNot(gone.contains).toList(),
      gone.contains(anchor) ? range.firstOrNull : anchor,
      range,
    );
  }
}
