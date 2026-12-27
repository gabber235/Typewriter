import "package:typewriter_panel/typewriter_panel.dart";

/// Edits how long something takes or lasts, typed the way people write it.
///
/// "36h", "1d 12h" and "1.5 days" all work, and while someone types the field
/// says in full what it understood. The arrows change the part at the cursor.
/// [suggestions] are one click away, or one number key while standing on the
/// field.
class DurationField extends StatelessWidget {
  const DurationField({
    required this.value,
    required this.onChanged,
    this.onCleared,
    this.format = const DurationFormat(),
    this.suggestions = const [],
    this.mixed = false,
    this.look = const FieldLook(),
    this.enabled = true,
    this.readOnly = false,
    this.semanticLabel,
    super.key,
  });

  final Duration? value;
  final ValueChanged<Duration> onChanged;

  /// Allows an empty field, see [ValidatedTextField.onCleared].
  final VoidCallback? onCleared;

  /// Sets the limits.
  final DurationFormat format;
  final List<Duration> suggestions;

  /// Whether the selected things hold different durations.
  final bool mixed;
  final FieldLook look;
  final bool enabled;
  final bool readOnly;
  final String? semanticLabel;

  /// The least width where the suggestions fit beside the text.
  static const _wide = 440.0;

  @override
  Widget build(BuildContext context) {
    final editable = enabled && !readOnly;
    final chips = editable && suggestions.isNotEmpty
        ? Wrap(
            spacing: context.spacing.space1,
            runSpacing: context.spacing.space1,
            children: [
              for (final suggestion in suggestions)
                ToggleChip(
                  label: format.write(suggestion),
                  selected: suggestion == value,
                  onChanged: (_) => onChanged(suggestion),
                ),
            ],
          )
        : null;
    Widget field({Widget? inside}) => ValidatedTextField<Duration>(
      value: value,
      format: format,
      mixed: mixed,
      onChanged: onChanged,
      onCleared: onCleared,
      enabled: enabled,
      readOnly: readOnly,
      semanticLabel: semanticLabel,
      look: look.copyWith(
        leading: look.leading ?? const Icones(Bi.stopwatch_fill, size: 18),
        trailing: [?inside, ...look.trailing],
      ),
      keys: FieldKeys(
        standing: [
          if (chips != null)
            ActionShortcut.number(
              command: FieldCommands.choosePreset,
              priority: 10,
              count: suggestions.length,
              onNumber: (_, index) => onChanged(suggestions[index]),
            ),
        ],
      ),
    );
    if (chips == null) return field();
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= _wide
          ? field(
              inside: Surface(color: look.fillOf(context), child: chips),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space2,
              children: [field(), chips],
            ),
    );
  }
}
