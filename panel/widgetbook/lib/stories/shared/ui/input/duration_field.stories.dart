import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart" hide DurationField;
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Any time a person writes, such as how long an invite link works.
///
/// Write it as "2 weeks", "1d 12h" or "90m", or press the buttons. They take a
/// day, an hour or a minute, whatever suits a time of that length.
@widgetbook.UseCase(
  name: "Duration field",
  type: DurationField,
  path: "Building blocks/Text fields",
)
Widget durationFieldUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SizedBox(
      width: 340,
      child: _Lasts(
        canBeEmpty: context.knobs.boolean(
          label: "Can be empty",
          initialValue: true,
        ),
      ),
    ),
  ),
);

class _Lasts extends HookWidget {
  const _Lasts({required this.canBeEmpty});

  final bool canBeEmpty;

  @override
  Widget build(BuildContext context) {
    final time = useState<Duration?>(7.days);
    return DurationField(
      value: time.value,
      format: const DurationFormat(
        minimum: Duration(minutes: 5),
        maximum: Duration(days: 365),
      ),
      semanticLabel: "Works for",
      help: time.value == null
          ? "Until you revoke it"
          : "Until ${clock.now().add(time.value!).spokenMoment}",
      onChanged: (value) => time.value = value,
      onCleared: canBeEmpty ? () => time.value = null : null,
    );
  }
}
