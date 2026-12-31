import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Date and time field",
  type: DateTimePickerField,
  path: "Building blocks/Color and date",
)
Widget dateTimePickerFieldUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    DateTimePickerFieldStory(
      includeDate: context.knobs.boolean(
        label: "Include date",
        initialValue: true,
      ),
      includeTime: context.knobs.boolean(
        label: "Include time",
        initialValue: true,
      ),
      showPicker: context.knobs.boolean(
        label: "Show picker action",
        initialValue: true,
      ),
      bounded: context.knobs.boolean(
        label: "Limit to the event window",
        initialValue: false,
      ),
      mixed: context.knobs.boolean(label: "Mixed selection"),
      field: context.knobs.field(),
    ),
  ),
);

/// Binds a seasonal event start so typed drafts and picker choices report the
/// timestamp they would write.
class DateTimePickerFieldStory extends HookWidget {
  const DateTimePickerFieldStory({
    this.includeDate = true,
    this.includeTime = true,
    this.showPicker = true,
    this.bounded = false,
    this.mixed = false,
    this.field = const FieldKnobs(),
    super.key,
  });

  final bool includeDate;
  final bool includeTime;
  final bool showPicker;
  final bool bounded;
  final bool mixed;
  final FieldKnobs field;

  @override
  Widget build(BuildContext context) {
    final bound = useState<DateTime?>(DateTime.utc(2026, 10, 31, 18, 30));
    final edited = useState(false);
    final showsMixed = mixed && !edited.value;
    final limits = bounded
        ? DateTimeLimits(
            earliest: DateTime.utc(2026, 10, 24),
            latest: DateTime.utc(2026, 11, 7, 23, 59, 59),
          )
        : const DateTimeLimits();
    final parts = !includeTime
        ? DateTimeParts.date
        : includeDate
        ? DateTimeParts.both
        : DateTimeParts.time;
    void changed(DateTime next) {
      edited.value = true;
      bound.value = next;
    }

    void cleared() {
      edited.value = true;
      bound.value = null;
    }

    return SizedBox(
      width: field.width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Text("Harvest festival start"),
          // A mixed selection shows no value until the user edits it; the
          // display knobs shape the field once it holds a value.
          if (showsMixed)
            DateTimePickerField(
              value: null,
              mixed: true,
              parts: parts,
              enabled: field.enabled,
              readOnly: field.readOnly,
              onChanged: changed,
              onCleared: cleared,
            )
          else
            DateTimePickerField(
              value: bound.value,
              parts: parts,
              showPicker: showPicker,
              limits: limits,
              enabled: field.enabled,
              readOnly: field.readOnly,
              onChanged: changed,
              onCleared: cleared,
            ),
          Text(switch ((showsMixed, bound.value)) {
            (true, _) => "Bound start: mixed",
            (_, null) => "Bound start: empty",
            (_, final value?) => "Bound start: ${value.toIso8601String()}",
          }),
        ],
      ),
    );
  }
}

@widgetbook.UseCase(
  name: "Date and time popup",
  type: DateTimePickerSurface,
  path: "Building blocks/Color and date",
)
Widget dateTimePickerSurfaceUseCase(BuildContext context) {
  final parts = context.knobs.object.dropdown(
    label: "Parts",
    options: DateTimeParts.values,
    initialOption: DateTimeParts.both,
    labelBuilder: (parts) => parts.label.formatted,
  );
  final bounded = context.knobs.boolean(label: "Limit to the event window");
  final choosing = context.knobs.object.segmented(
    label: "Choosing",
    options: const ["A day", "A month", "A year"],
    initialOption: "A day",
  );
  return Story(
    const [],
    presses: [
      if (parts.hasDate)
        ...switch (choosing) {
          "A month" => [Press.on("October")],
          "A year" => [Press.on("2026")],
          _ => const [],
        },
    ],
    at: PanelLocation.component(
      DateTimePickerSurfaceStory(
        parts: parts,
        limits: bounded
            ? DateTimeLimits(
                earliest: DateTime.utc(2026, 10, 24),
                latest: DateTime.utc(2026, 11, 7, 23, 59, 59),
              )
            : const DateTimeLimits(),
      ),
    ),
  );
}

/// The open date and time popup of a seasonal event start, keeping the
/// moment it picks.
class DateTimePickerSurfaceStory extends HookWidget {
  const DateTimePickerSurfaceStory({
    required this.parts,
    required this.limits,
    super.key,
  });

  final DateTimeParts parts;
  final DateTimeLimits limits;

  @override
  Widget build(BuildContext context) {
    final value = useState(DateTime.utc(2026, 10, 31, 18, 30));
    return SizedBox(
      width: 360,
      child: DateTimePickerSurface(
        value: value.value,
        parts: parts,
        limits: limits,
        enabled: true,
        onChanged: (next) => value.value = next,
      ),
    );
  }
}
