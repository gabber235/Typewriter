import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The color of a Tag, with the popup that picks one. What a person types,
/// drags or picks shows in both of them.
@widgetbook.UseCase(
  name: "Color field",
  type: ColorPickerField,
  path: "Building blocks/Fields",
)
Widget colorPickerFieldUseCase(BuildContext context) {
  final value = context.knobs.object.dropdown<String>(
    label: "Value",
    options: [..._values.keys, _differs],
    initialOption: _values.keys.first,
  );
  final written = context.knobs.object.segmented(
    label: "Written as",
    options: ColorFieldFormat.values,
    initialOption: ColorFieldFormat.hex,
    labelBuilder: _named,
  );
  final field = context.knobs.field();
  return Story(
    const [],
    presses: field.enabled
        ? context.knobs.startsOpen([
            Press.on("Open color picker"),
            if (written != ColorFieldFormat.hex) Press.on(_named(written)),
          ])
        : const [],
    at: PanelLocation.component(
      _TagColor(
        initial: _values[value],
        mixed: value == _differs,
        written: written,
        includeAlpha: context.knobs.boolean(
          label: "Can be see through",
          initialValue: true,
        ),
        plain: context.knobs.boolean(
          label: "Without a swatch, formats and offered colors",
        ),
        field: field,
      ),
    ),
  );
}

const _values = {
  "A color": Color(0xff3f51b5),
  "A see through color": Color(0x807c4dff),
  "Nothing yet": null,
};

/// Several Tags are selected, and their colors are not the same.
const _differs = "Several that differ";

const _offeredSwatches = [0xFFE74C3C, 0xFF3498DB, 0xFF2ECC71];

String _named(ColorFieldFormat format) => switch (format) {
  ColorFieldFormat.hex => "Hex",
  ColorFieldFormat.rgb => "RGB",
  ColorFieldFormat.hsl => "HSL",
};

class _TagColor extends HookWidget {
  const _TagColor({
    required this.initial,
    required this.mixed,
    required this.written,
    required this.includeAlpha,
    required this.plain,
    required this.field,
  });

  final Color? initial;
  final bool mixed;
  final ColorFieldFormat written;
  final bool includeAlpha;
  final bool plain;
  final FieldKnobs field;

  @override
  Widget build(BuildContext context) {
    final color = useState(initial);
    final differs = useState(mixed);
    void become(Color? next) {
      differs.value = false;
      color.value = next;
    }

    return SizedBox(
      width: 420,
      child: ColorPickerField(
        semanticLabel: "Color",
        color: color.value,
        mixed: differs.value,
        includeAlpha: includeAlpha,
        editingFormat: written,
        showSwatch: !plain,
        parts: ColorPickerParts(
          formats: !plain,
          swatches: plain ? const [] : _offeredSwatches,
        ),
        enabled: field.enabled,
        readOnly: field.readOnly,
        onChanged: become,
        onCleared: () => become(null),
      ),
    );
  }
}
