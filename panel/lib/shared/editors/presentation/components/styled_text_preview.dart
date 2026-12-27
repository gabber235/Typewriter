import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "styled_text_preview.freezed.dart";

/// One stretch of a [StyledTextPreview], as the SDK's `StyledTextRun`.
@freezed
abstract class StyledTextRun with _$StyledTextRun {
  const factory StyledTextRun(
    String text, {
    Color? color,
    @Default(false) bool bold,
    @Default(false) bool italic,
    @Default(false) bool underlined,
    @Default(false) bool strikethrough,
    @Default(false) bool obfuscated,

    /// The text only names what the player's own game writes here.
    @Default(false) bool placeholder,
  }) = _StyledTextRun;

  const StyledTextRun._();

  /// The runs of the SDK's `StyledText`, or null for a value of another shape.
  static List<StyledTextRun>? listFrom(skir.DataValue value) {
    final items = value.recordFields?["runs"];
    if (items is! skir.DataValue_listValueWrapper) return null;
    final runs = <StyledTextRun>[];
    for (final item in items.value.items) {
      final fields = item.value.recordFields;
      final text = fields?["text"]?.text;
      if (fields == null || text == null) return null;
      bool has(String name) => fields[name] == skir.DataValue.wrapBoolean(true);
      runs.add(
        StyledTextRun(
          text,
          color: fields["color"]?.asColorOrNull,
          bold: has("bold"),
          italic: has("italic"),
          underlined: has("underlined"),
          strikethrough: has("strikethrough"),
          obfuscated: has("obfuscated"),
          placeholder: has("placeholder"),
        ),
      );
    }
    return runs;
  }
}

/// Shows text the way a player reads it: on the dark ground of a game, in both
/// themes of the panel, since a creator chose its colors for that ground.
class StyledTextPreview extends StatelessWidget {
  const StyledTextPreview({required this.runs, super.key});

  static final _colors = buildTypewriterColors(Brightness.dark);

  final List<StyledTextRun> runs;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodyMedium!.copyWith(
      color: _colors.contentPrimary,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _colors.canvas,
        borderRadius: context.shapes.smallBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.space3,
          vertical: context.spacing.space2,
        ),
        child: Text.rich(
          TextSpan(children: [for (final run in runs) _span(run, style)]),
          style: style,
        ),
      ),
    );
  }

  TextSpan _span(StyledTextRun run, TextStyle style) => TextSpan(
    // Nobody can read these letters in the game, which keeps changing them.
    text: run.obfuscated
        ? run.text.replaceAll(RegExp(r"\S", unicode: true), "▒")
        : run.text,
    style: style.copyWith(
      color: run.color,
      backgroundColor: run.placeholder ? _colors.surfaceEmphasized : null,
      fontVariations: run.bold ? const [boldWeight] : null,
      fontStyle: run.italic ? FontStyle.italic : null,
      decoration: TextDecoration.combine([
        if (run.underlined) TextDecoration.underline,
        if (run.strikethrough) TextDecoration.lineThrough,
      ]),
      decorationColor: run.color,
    ),
  );
}
