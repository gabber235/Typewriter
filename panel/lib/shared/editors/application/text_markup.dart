import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// How a piece of a text looks by the tags around it.
@immutable
final class MarkedLook {
  const MarkedLook({
    this.color,
    this.bold = false,
    this.italic = false,
    this.underlined = false,
    this.strikethrough = false,
  });

  final Color? color;
  final bool bold;
  final bool italic;
  final bool underlined;
  final bool strikethrough;

  /// This look on [background], in a color that can be read there.
  TextStyle styleOn(Color background) {
    final color = this.color?.readableOn(background, contrast: 3);
    return TextStyle(
      color: color,
      fontVariations: bold ? const [boldWeight] : null,
      fontStyle: italic ? FontStyle.italic : null,
      decorationColor: color,
      decoration: underlined || strikethrough
          ? TextDecoration.combine([
              if (underlined) TextDecoration.underline,
              if (strikethrough) TextDecoration.lineThrough,
            ])
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MarkedLook &&
      other.color == color &&
      other.bold == bold &&
      other.italic == italic &&
      other.underlined == underlined &&
      other.strikethrough == strikethrough;

  @override
  int get hashCode =>
      Object.hash(color, bold, italic, underlined, strikethrough);
}

/// The text from [start] up to [end], which is a tag itself or looks like
/// [look].
@immutable
final class MarkedSpan {
  const MarkedSpan(this.start, this.end, this.look);

  const MarkedSpan.tag(this.start, this.end) : look = null;

  final int start;
  final int end;

  /// Null for a tag.
  final MarkedLook? look;
}

extension TextMarkupReading on skir.TextMarkup {
  static final _tag = RegExp(
    """<(/?)([!?]?[a-z0-9_#-]+)((?::(?:"[^"]*"|'[^']*'|[^:<>"'])*)*)/?>""",
    caseSensitive: false,
  );
  static final _argument = RegExp(""":("[^"]*"|'[^']*'|[^:]*)""");
  static final _digits = RegExp(r"^#[0-9a-f]{6}$");

  /// What the tags in [text] make of it, in order. Text between two spans is
  /// as plain as without any tag.
  ///
  /// Only the [parts] of [text] are read, as one text with something between
  /// them that is no text, such as the values in a template.
  List<MarkedSpan> spansOf(String text, {List<TextRange>? parts}) {
    final open = <_OpenTag>[];
    final pieces = <(TextRange, List<_OpenTag>)>[];
    final spans = <MarkedSpan>[];
    var letters = 0;

    void add(int start, int end) {
      if (end <= start) return;
      if (open.isNotEmpty) {
        pieces.add((TextRange(start: start, end: end), [...open]));
      }
      letters += text.substring(start, end).characters.length;
    }

    void close(int from) {
      for (final tag in open.skip(from)) {
        tag.to = letters;
      }
      open.length = from;
    }

    for (final part in parts ?? [TextRange(start: 0, end: text.length)]) {
      var from = part.start;
      for (final found in _tag.allMatches(part.textInside(text))) {
        final (start, end) = (part.start + found.start, part.start + found.end);
        if (start > part.start && text[start - 1] == r"\") continue;
        final name = found[2]!.toLowerCase();
        final closes = found[1]!.isNotEmpty
            ? open.lastIndexWhere((tag) => tag.name == name)
            : null;
        final look = _lookOf(name);
        // A tag nobody knows is text, and so is the end of one that is not open.
        if (closes == -1 || closes == null && look == null) continue;
        add(from, start);
        spans.add(MarkedSpan.tag(start, end));
        from = end;
        if (closes != null) {
          close(closes);
        } else if (look == skir.MarkupLook.plain) {
          close(0);
        } else {
          open.add(_OpenTag(name, look!, _colorsOf(name, found[3]!), letters));
        }
      }
      add(from, part.end);
    }
    close(0);

    for (final (range, tags) in pieces) {
      _look(text, range, tags, spans);
    }
    return spans..sort((a, b) => a.start - b.start);
  }

  /// Adds how [tags] make the text in [range] look to [spans]: as one piece, or
  /// letter by letter where colors blend over it.
  void _look(
    String text,
    TextRange range,
    List<_OpenTag> tags,
    List<MarkedSpan> spans,
  ) {
    final colored = tags.lastWhereOrNull((tag) => tag.colors.isNotEmpty);
    bool has(skir.MarkupLook look) => tags.any((tag) => tag.look == look);
    MarkedLook look(Color? color) => MarkedLook(
      color: color,
      bold: has(skir.MarkupLook.bold),
      italic: has(skir.MarkupLook.italic),
      underlined: has(skir.MarkupLook.underlined),
      strikethrough: has(skir.MarkupLook.strikethrough),
    );
    if (colored == null || colored.colors.length == 1) {
      final only = look(colored?.colors.single);
      if (only == const MarkedLook()) return;
      spans.add(MarkedSpan(range.start, range.end, only));
      return;
    }
    var start = range.start;
    for (final letter in range.textInside(text).characters) {
      spans.add(
        MarkedSpan(start, start + letter.length, look(colored.nextColor())),
      );
      start += letter.length;
    }
  }

  skir.MarkupLook? _lookOf(String name) => _digits.hasMatch(name)
      ? skir.MarkupLook.unseen
      : tags.firstWhereOrNull((tag) => tag.name == name)?.look;

  Color? _colorOf(String name) => _digits.hasMatch(name)
      ? Color(0xFF000000 | int.parse(name.substring(1), radix: 16))
      : switch (_lookOf(name)) {
          skir.MarkupLook_colorWrapper(:final value) => Color(value),
          _ => null,
        };

  List<Color> _colorsOf(String name, String arguments) => [
    if (_lookOf(name) == skir.MarkupLook.givenColors)
      for (final argument in _argument.allMatches(arguments))
        ?_colorOf(argument[1]!.toLowerCase())
    else
      ?_colorOf(name),
  ];
}

/// A tag whose end was not read yet, which opened after [from] letters.
final class _OpenTag {
  _OpenTag(this.name, this.look, this.colors, this.from);

  final String name;
  final skir.MarkupLook look;
  final List<Color> colors;
  final int from;

  /// After how many letters it ends.
  int to = 0;
  var _colored = 0;

  /// The color of the next letter in it.
  Color nextColor() {
    final last = max(to - from - 1, 1);
    final at = _colored++ / last * (colors.length - 1);
    final before = at.floor().clamp(0, colors.length - 2);
    return Color.lerp(colors[before], colors[before + 1], at - before)!;
  }
}
