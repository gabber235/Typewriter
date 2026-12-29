import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A [FieldDifference] in the words a person reads.
@immutable
final class ToldChange {
  ToldChange(
    FieldDifference difference,
    AuthoringDocument document,
    skir.TypeSelection configuration,
  ) : this._(
        difference,
        document,
        document.catalog.valueTypeAt(configuration, difference.path),
      );

  ToldChange._(this.difference, AuthoringDocument document, skir.TypeUse? type)
    : name = difference.names.last.sentenceCase(),
      before = difference.before?.describe(document, type: type),
      after = difference.after?.describe(document, type: type);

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
  skir.TypeSelection configuration,
) {
  final parts = <String, List<ToldChange>>{};
  for (final difference in differences) {
    final part = difference.names.take(difference.names.length - 1).join(", ");
    (parts[part] ??= []).add(ToldChange(difference, document, configuration));
  }
  return [
    for (final name in ["", ...parts.keys.where((it) => it.isNotEmpty)])
      for (final changes in (parts[name] ?? const <ToldChange>[]).slices(
        _mostTogether,
      ))
        ToldPart(
          name: name.isEmpty ? null : name.sentenceCase(),
          texts: changes.where((it) => !it.isShort).toList(),
          values: changes.where((it) => it.isShort).toList(),
        ),
  ];
}
