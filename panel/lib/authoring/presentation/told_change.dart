import "package:typewriter_panel/typewriter_panel.dart";

/// A [FieldDifference] in the words a person reads.
@immutable
final class ToldChange {
  ToldChange(this.difference, AuthoringDocument document)
    : name = _sentence(difference.names.last),
      before = difference.before?.describe(document),
      after = difference.after?.describe(document);

  final FieldDifference difference;
  final String name;

  /// Null for something that was added.
  final String? before;

  /// Null for something that was removed.
  final String? after;

  static const _shortest = 32;
  static const _shortPair = 48;

  /// Whether what it was and what it is fit on a line with others.
  bool get isShort {
    final lengths = [?before?.length, ?after?.length];
    return before != after &&
        lengths.every((it) => it <= _shortest) &&
        lengths.sum <= _shortPair &&
        !"$before$after".contains("\n");
  }
}

/// The changes of one part of a resource, such as a line of a dialogue. Values
/// that take a word go together, so the longer [texts] stand out.
@immutable
final class ToldPart {
  const ToldPart({required this.texts, required this.values, this.name});

  /// Null for what is in the resource itself.
  final String? name;
  final List<ToldChange> texts;
  final List<ToldChange> values;

  int get length => texts.length + values.length;
}

/// The most changes in one part. The rest of a long list follows in parts of
/// their own, so a list of parts never has to draw all of them.
const _mostTogether = 12;

/// [differences] by the part they are in, with those of the resource itself
/// first.
List<ToldPart> toldParts(
  Iterable<FieldDifference> differences,
  AuthoringDocument document,
) {
  final parts = <String, List<ToldChange>>{};
  for (final difference in differences) {
    final part = difference.names.take(difference.names.length - 1).join(", ");
    (parts[part] ??= []).add(ToldChange(difference, document));
  }
  return [
    for (final name in ["", ...parts.keys.where((it) => it.isNotEmpty)])
      for (final changes in (parts[name] ?? const <ToldChange>[]).slices(
        _mostTogether,
      ))
        ToldPart(
          name: name.isEmpty ? null : _sentence(name),
          texts: changes.where((it) => !it.isShort).toList(),
          values: changes.where((it) => it.isShort).toList(),
        ),
  ];
}

/// Only the first word starts with a capital, except for names in capitals.
String _sentence(String name) => name
    .split(" ")
    .mapIndexed(
      (index, word) =>
          index == 0 || word.length > 1 && word == word.toUpperCase()
          ? word
          : word.toLowerCase(),
    )
    .join(" ");
