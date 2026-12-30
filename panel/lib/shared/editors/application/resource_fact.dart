import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The one thing of [value] that tells what it does, next to its name: its
/// first written text, else how many ways it leads or its first number. Null
/// when nothing is filled in yet.
String? resourceFact(skir.DataValue value) {
  final fields = [
    for (final field in value.authoredRecord?.fields ?? <skir.FieldValue>[])
      if (field.name != "name") (field.name, _written(field.value)),
  ];
  for (final (_, written) in fields) {
    if (written?.authoredString?.trim() case final text? when text.isNotEmpty) {
      return _unquoted(text);
    }
  }
  for (final (_, written) in fields) {
    final ways = written?.authoredItems
        ?.where((item) => item.value.authoredRecord != null)
        .length;
    if (ways != null && ways > 1) return "$ways ways on";
  }
  for (final (name, written) in fields) {
    if (written?.authoredInteger case final number?) {
      return "${_words(name)} $number";
    }
  }
  return null;
}

/// The kind [name] as a card shows it. A type of one other type, such as an
/// event of something, is best known by that one.
String resourceKind(String name) =>
    RegExp(r"^[^<]+<([^<>,]+)>$").firstMatch(name)?.group(1) ?? name;

/// What a creator wrote in [value], which may stand in a variable as itself or
/// as the source of a formula.
skir.DataValue? _written(skir.DataValue value) =>
    switch (value.authoredField("formula")) {
      final formula? => formula.authoredField("source"),
      null => value.authoredField("value") ?? value,
    };

/// A formula that is only a text, as that text.
String _unquoted(String text) {
  final only = RegExp(r'^"([^"]*)"$').firstMatch(text)?.group(1);
  return (only ?? text).replaceAll(RegExp(r"\s+"), " ");
}

String _words(String field) {
  final words = field.replaceAllMapped(
    RegExp("[A-Z]"),
    (it) => " ${it[0]!.toLowerCase()}",
  );
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}
