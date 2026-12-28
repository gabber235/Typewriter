import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// [formula] once its creator made [text] of it, stating which names they left
/// alone, or null when its new source says enough by itself.
///
/// A creator who reads [display] sees names as they are now, so the text alone
/// cannot say whether they kept a name or wrote it: two elements can have
/// swapped names, and a deleted one can have a namesake. Each reference of the
/// result stands where its name is in [text], beside one that covers nothing
/// and marks them as stated. A name that was touched has none, so the Realm
/// binds it as a new one.
skir.DataValue? restatedFormula(
  skir.DataValue formula,
  String text, {
  skir.FormulaDisplay? display,
}) {
  final source = formula.authoredField("source")?.authoredString;
  final references = formula.authoredField("references");
  final items = [
    for (final item in references?.authoredItems ?? const <skir.ListItem>[])
      if (item._span != null) item,
  ];
  final keys = [
    for (final item in items)
      if (item._isKey) item,
  ];
  if (source == null || references == null || items.isEmpty) return null;
  final stated = items.any((item) => item._marks);
  final shown = stated ? null : display;
  final before = shown?.text ?? source;
  final needed =
      stated || before != source || items.any((item) => item._isDeleted);
  if (!needed) return null;
  final names = [
    for (final item in items)
      if (!item._marks && !item._isKey)
        if (_shownAt(item._span, shown) case final at?)
          if (at.start < at.end && at.end <= before.length) (item, at),
  ];
  final kept = _keptNames(names, before, text);
  return formula.withAuthoredPayload(
    skir.DataValue.createRecord(
      fields: [
        for (final field in formula.authoredRecord!.fields)
          skir.FieldValue(
            name: field.name,
            value: switch (field.name) {
              "source" => field.value.withAuthoredPayload(
                skir.DataValue.wrapStringValue(text),
              ),
              "references" => field.value.withAuthoredPayload(
                skir.DataValue.createListValue(
                  items: [
                    items.first._asMark,
                    for (final (item, at) in kept) ...[
                      item._movedTo(at),
                      for (final key in keys)
                        if (key._span == item._span) key._movedTo(at),
                    ],
                  ],
                ),
              ),
              _ => field.value,
            },
          ),
      ],
    ),
  );
}

/// [formula] with [text] in it as if a creator just wrote it: which things its
/// names mean is still open.
skir.DataValue unboundFormula(skir.DataValue formula, String text) =>
    formula._with({
      if (formula.authoredField("source") case final source?)
        "source": source.withAuthoredPayload(
          skir.DataValue.wrapStringValue(text),
        ),
      if (formula.authoredField("references") case final references?)
        "references": references.withAuthoredPayload(
          skir.DataValue.createListValue(items: const []),
        ),
    });

skir.FormulaTextSpan? _shownAt(
  skir.FormulaTextSpan? stored,
  skir.FormulaDisplay? display,
) => display == null
    ? stored
    : display.names.firstWhereOrNull((name) => name.stored == stored)?.shown;

/// The [names] of [before] that [text] still has, where they are in it.
Iterable<(skir.ListItem, skir.FormulaTextSpan)> _keptNames(
  List<(skir.ListItem, skir.FormulaTextSpan)> names,
  String before,
  String text,
) {
  final head = _commonStart(before, text);
  final tail = _commonEnd(before, text);
  final moved = text.length - before.length;
  bool endsWhereItDid(skir.FormulaTextSpan was, skir.FormulaTextSpan now) =>
      _joins(before, was) == _joins(text, now);

  skir.FormulaTextSpan? kept(skir.ListItem item, skir.FormulaTextSpan at) {
    final later = skir.FormulaTextSpan(
      start: at.start + moved,
      end: at.end + moved,
    );
    final inHead = at.end <= head && endsWhereItDid(at, at);
    final inTail =
        at.start >= before.length - tail && endsWhereItDid(at, later);
    if (!inHead || !inTail || moved == 0) {
      return inHead
          ? at
          : inTail
          ? later
          : null;
    }
    // Repeated text was added or removed, which does not show where. That
    // matters only between two names that read the same and mean another thing.
    final word = before.substring(at.start, at.end);
    final namesake = names.any(
      (other) =>
          before.substring(other.$2.start, other.$2.end) == word &&
          !other.$1._meansSameAs(item),
    );
    return namesake ? null : at;
  }

  final claims = <skir.FormulaTextSpan, List<skir.ListItem>>{};
  for (final (item, at) in names) {
    if (kept(item, at) case final now?) (claims[now] ??= []).add(item);
  }
  return [
    for (final MapEntry(key: at, value: items) in claims.entries)
      if (items.every(items.first._meansSameAs)) (items.first, at),
  ];
}

/// Whether a letter or digit touches the name at [at] of [text] on either
/// side, which makes a plain name another one.
(bool, bool) _joins(String text, skir.FormulaTextSpan at) => (
  at.start > 0 && _wordEnd.hasMatch(text.substring(0, at.start)),
  at.end < text.length && _wordStart.hasMatch(text.substring(at.end)),
);

final _wordEnd = RegExp(r"[\p{L}\p{N}_]$", unicode: true);
final _wordStart = RegExp(r"^[\p{L}\p{N}_]", unicode: true);

int _commonStart(String one, String other) {
  final limit = min(one.length, other.length);
  var length = 0;
  while (length < limit && one.codeUnitAt(length) == other.codeUnitAt(length)) {
    length++;
  }
  return length;
}

int _commonEnd(String one, String other) {
  final limit = min(one.length, other.length);
  var length = 0;
  while (length < limit &&
      one.codeUnitAt(one.length - 1 - length) ==
          other.codeUnitAt(other.length - 1 - length)) {
    length++;
  }
  return length;
}

/// A stored formula reference.
extension on skir.ListItem {
  skir.FormulaTextSpan? get _span {
    final at = value.authoredField("at");
    final start = at?.authoredField("start")?.authoredInteger;
    final end = at?.authoredField("end")?.authoredInteger;
    return start == null || end == null
        ? null
        : skir.FormulaTextSpan(start: start.toInt(), end: end.toInt());
  }

  /// Whether this says where the variable named at the same place takes a key
  /// from, which no text shows.
  bool get _isKey => value.authoredField("key")?.authoredString != null;

  bool get _isDeleted => value.authoredField("target")?.authoredLink == null;

  /// Whether this only marks the references beside it as stated.
  bool get _marks {
    final span = _span;
    return _isDeleted && span != null && span.start == 0 && span.end == 0;
  }

  bool _meansSameAs(skir.ListItem other) =>
      value.authoredField("target")?.authoredLink?.target ==
          other.value.authoredField("target")?.authoredLink?.target &&
      value.authoredField("output")?.authoredString ==
          other.value.authoredField("output")?.authoredString;

  skir.ListItem _movedTo(skir.FormulaTextSpan at) => skir.ListItem(
    id: id,
    value: value._with({"at": value.authoredField("at")!._spanning(at)}),
  );

  skir.ListItem get _asMark => skir.ListItem(
    id: skir.ItemId(value: "panel:stated"),
    value: value._with({
      "at": value
          .authoredField("at")!
          ._spanning(skir.FormulaTextSpan(start: 0, end: 0)),
      "target": skir.DataValue.unfilled,
      "output": skir.DataValue.null_,
      "key": skir.DataValue.null_,
    }),
  );
}

extension on skir.DataValue {
  /// This record with the [changed] ones of the fields it has.
  skir.DataValue _with(Map<String, skir.DataValue> changed) =>
      withAuthoredPayload(
        skir.DataValue.createRecord(
          fields: [
            for (final field in authoredRecord!.fields)
              skir.FieldValue(
                name: field.name,
                value: changed[field.name] ?? field.value,
              ),
          ],
        ),
      );

  skir.DataValue _spanning(skir.FormulaTextSpan at) => _with({
    "start": skir.DataValue.wrapInteger("${at.start}"),
    "end": skir.DataValue.wrapInteger("${at.end}"),
  });
}
