import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

const _colors = {
  "black": 0xff000000,
  "gray": 0xffaaaaaa,
  "dark_gray": 0xff555555,
  "white": 0xffffffff,
  "red": 0xffff5555,
  "gold": 0xffffaa00,
  "yellow": 0xffffff55,
  "green": 0xff55ff55,
  "aqua": 0xff55ffff,
  "blue": 0xff5555ff,
  "light_purple": 0xffff55ff,
};

const _styles = {"bold", "italic", "underlined", "strikethrough"};

/// What the Realm answers for a preview of [source], which holds tags such as
/// `<gold>` and `<bold>`. It knows the tags the examples use; the Realm knows
/// all of them.
skir.ComputationResult formattedText(String source) {
  final open = <String>[];
  final runs = <skir.DataValue>[];
  var at = 0;
  void close(int end) {
    if (end > at) runs.add(_run(source.substring(at, end), open));
  }

  for (final tag in RegExp("<(/?)([a-z_]+)>").allMatches(source)) {
    final name = tag[2]!;
    if (!_colors.containsKey(name) && !_styles.contains(name)) continue;
    close(tag.start);
    at = tag.end;
    if (tag[1]!.isEmpty) {
      open.add(name);
    } else {
      final last = open.lastIndexOf(name);
      if (last >= 0) open.removeAt(last);
    }
  }
  close(source.length);
  return skir.ComputationResult.createSuccess(
    invocationId: skir.InvocationId(value: "formatted"),
    value: _record({
      "runs": skir.DataValue.createListValue(
        items: [
          for (final (index, run) in runs.indexed)
            skir.ListItem(
              id: skir.ItemId(value: "$index"),
              value: run,
            ),
        ],
      ),
    }),
  );
}

skir.DataValue _run(String text, List<String> open) {
  final color = open.where(_colors.containsKey).lastOrNull;
  return _record({
    "text": skir.DataValue.wrapStringValue(text),
    if (color != null) "color": skir.DataValue.wrapInteger("${_colors[color]}"),
    for (final style in _styles)
      style: skir.DataValue.wrapBoolean(open.contains(style)),
  });
}

skir.DataValue _record(Map<String, skir.DataValue> fields) =>
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    );
