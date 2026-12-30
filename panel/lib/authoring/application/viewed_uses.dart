import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "viewed_uses.g.dart";

/// The use whose values the pages of a book show in this tab, by that book. A
/// book that is not in it shows its own values.
@Riverpod(keepAlive: true)
class ViewedUses extends _$ViewedUses {
  @override
  Map<skir.ResourceId, skir.ResourceId> build(AuthoringScope scope) => const {};

  /// Shows [book] with the values of [use], or with its own without one.
  void view(skir.ResourceId book, skir.ResourceId? use) => state = {
    for (final MapEntry(:key, :value) in state.entries)
      if (key != book) key: value,
    book: ?use,
  };
}

extension ViewedAsUse on AuthoringDocument {
  /// The fields of [record], stored for [id], with the value that the viewed use of its book
  /// fills in. What the use leaves open keeps the value of the book.
  Iterable<skir.FieldValue> fieldsViewedAs(
    skir.ResourceId id,
    skir.AuthoringRecord record,
    Map<skir.ResourceId, skir.ResourceId> viewed,
  ) {
    for (final MapEntry(key: book, value: use) in viewed.entries) {
      if (bookOfUse(use, catalog) != book) continue;
      if (!filledPerUse(book).contains(id)) continue;
      final filled = filledBy(use, id);
      if (filled == null) continue;
      return [
        for (final field in record.fields)
          if (field.name == "value")
            skir.FieldValue(name: field.name, value: filled)
          else
            field,
      ];
    }
    return record.fields;
  }
}
