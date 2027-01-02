import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// When the harvest festival starts, with the popup that picks a day and a
/// time. Dates outside of what is allowed cannot be picked.
@widgetbook.UseCase(
  name: "Date and time field",
  type: DateTimePickerField,
  path: "Building blocks/Fields",
)
Widget dateTimePickerFieldUseCase(BuildContext context) {
  final value = context.knobs.object.dropdown<String>(
    label: "Value",
    options: const ["A moment", "Nothing yet", _differs],
    initialOption: "A moment",
  );
  final parts = context.knobs.object.segmented(
    label: "Asks for",
    options: DateTimeParts.values,
    initialOption: DateTimeParts.both,
    labelBuilder: (parts) => parts.label.formatted,
  );
  final choosing = context.knobs.object.segmented(
    label: "Choosing",
    options: const ["A day", "A month", "A year"],
    initialOption: "A day",
  );
  final typed = context.knobs.boolean(label: "Can only be typed");
  final field = context.knobs.field();
  final opens = field.enabled && !field.readOnly && !typed;
  return Story(
    const [],
    presses: opens
        ? context.knobs.startsOpen([
            Press.on("Open picker"),
            if (parts.hasDate && value == "A moment")
              ...switch (choosing) {
                "A month" => [Press.on("October")],
                "A year" => [Press.on("2026")],
                _ => const [],
              },
          ])
        : const [],
    at: PanelLocation.component(
      _FestivalStart(
        initial: value == "A moment"
            ? DateTime.utc(2026, 10, 31, 18, 30)
            : null,
        mixed: value == _differs,
        parts: parts,
        showPicker: !typed,
        limits: context.knobs.boolean(label: "Only around the festival")
            ? DateTimeLimits(
                earliest: DateTime.utc(2026, 10, 24),
                latest: DateTime.utc(2026, 11, 7, 23, 59, 59),
              )
            : const DateTimeLimits(),
        field: field,
      ),
    ),
  );
}

/// Several events are selected, and they do not start together.
const _differs = "Several that differ";

class _FestivalStart extends HookWidget {
  const _FestivalStart({
    required this.initial,
    required this.mixed,
    required this.parts,
    required this.showPicker,
    required this.limits,
    required this.field,
  });

  final DateTime? initial;
  final bool mixed;
  final DateTimeParts parts;
  final bool showPicker;
  final DateTimeLimits limits;
  final FieldKnobs field;

  @override
  Widget build(BuildContext context) {
    final value = useState(initial);
    final differs = useState(mixed);
    void become(DateTime? next) {
      differs.value = false;
      value.value = next;
    }

    return SizedBox(
      width: 420,
      child: DateTimePickerField(
        value: value.value,
        mixed: differs.value,
        parts: parts,
        showPicker: showPicker,
        limits: limits,
        enabled: field.enabled,
        readOnly: field.readOnly,
        onChanged: become,
        onCleared: () => become(null),
      ),
    );
  }
}
