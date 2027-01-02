import "package:typewriter_panel/typewriter_panel.dart";

/// Any time a person writes, with buttons for a little less or more.
///
/// It reads and writes the same as the duration field of an editor, and says
/// the time in words while nobody types.
class DurationField extends StatelessWidget {
  const DurationField({
    required this.value,
    required this.onChanged,
    this.format = const DurationFormat(),
    this.onCleared,
    this.controller,
    this.semanticLabel,
    this.help,
    super.key,
  });

  /// Null while it is empty.
  final Duration? value;
  final ValueChanged<Duration> onChanged;
  final DurationFormat format;

  /// Allows an empty field.
  final VoidCallback? onCleared;
  final TextEditingController? controller;
  final String? semanticLabel;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    VoidCallback? steps(int by) =>
        switch (value == null ? null : format.next(value, by)) {
          final next? => () => onChanged(next),
          null => null,
        };
    return SteppedField(
      child: ValidatedTextField<Duration>(
        value: value,
        format: format,
        display: format.explain,
        controller: controller,
        onChanged: onChanged,
        onCleared: onCleared,
        semanticLabel: semanticLabel,
        look: FieldLook(
          leading: const Icon(Icons.timer_outlined),
          help: help,
          trailing: [
            StepButtons(
              onLess: steps(-1),
              onMore: steps(1),
              less: "Decrease duration",
              more: "Increase duration",
            ),
          ],
        ),
      ),
    );
  }
}
