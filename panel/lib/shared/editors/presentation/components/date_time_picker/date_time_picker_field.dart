import "package:typewriter_panel/typewriter_panel.dart";

/// Edits one date, one time, or one date and time value.
///
/// The parent owns [value] and receives valid updates through [onChanged].
/// Closing the picker keeps the current value. The picker starts at the current
/// value, or at the start of today, while [mixed] says that the first selection
/// replaces several differing values. Supply [onCleared] to allow empty text to
/// remove the value.
class DateTimePickerField extends HookConsumerWidget {
  const DateTimePickerField({
    required this.value,
    required this.parts,
    required this.onChanged,
    this.mixed = false,
    this.onCleared,
    this.onDone,
    this.limits = const DateTimeLimits(),
    this.validator,
    this.display,
    this.selectsAll = false,
    this.showPicker = true,
    this.popup = const PickerPopup(),
    this.look = const FieldLook(),
    this.statesController,
    this.enabled = true,
    this.readOnly = false,
    super.key,
  }) : assert(!mixed || value == null);

  final DateTime? value;

  /// Whether selected owners disagree, independently of an empty timestamp.
  final bool mixed;
  final DateTimeParts parts;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback? onCleared;

  /// Receives the text of the value once a person is done with it, by typing or
  /// in the picker.
  final ValueChanged<TextEditingValue>? onDone;
  final DateTimeLimits limits;
  final String? Function(DateTime)? validator;
  final String Function(DateTime)? display;
  final bool selectsAll;
  final bool showPicker;
  final PickerPopup popup;
  final FieldLook look;
  final WidgetStatesController? statesController;
  final bool enabled;
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidate = useRef(value);
    final pickerScope = useMemoized(
      () => FocusScopeNode(
        debugLabel: "Date and time picker",
        traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      ),
    );
    useEffect(() => pickerScope.dispose, [pickerScope]);

    final replacementSeed = useMemoized(() {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day);
    });

    final editable = enabled && !readOnly;
    final currentValue = value;
    final pickerValue = currentValue ?? replacementSeed;
    final format = dateTimeEditorFormat(
      includeDate: parts.hasDate,
      includeTime: parts.hasTime,
    );
    String write(DateTime value) => value.toEditorText(
      includeDate: parts.hasDate,
      includeTime: parts.hasTime,
    );

    Future<void> copyValue() async {
      if (currentValue == null) return;
      await Clipboard.setData(ClipboardData(text: write(currentValue)));
    }

    return PickerAnchor(
      size: const Size(316, 610),
      popup: popup,
      onOpen: () => candidate.value = value,
      onClose: () {
        if (candidate.value case final chosen?) {
          onDone?.call(TextEditingValue(text: write(chosen)));
        }
      },
      picker: (context, picker) => RegisteredActionShortcuts(
        shortcuts: [
          ActionShortcut(
            command: FieldCommands.togglePicker,
            priority: 0,
            onInvoke: (_) => picker.close(),
          ),
        ],
        child: FocusScope(
          node: pickerScope,
          child: DateTimePickerSurface(
            value: pickerValue,
            parts: parts,
            limits: limits,
            popup: popup,
            enabled: editable,
            replacing: mixed,
            onChanged: (next) {
              candidate.value = next;
              onChanged(next);
            },
          ),
        ),
      ),
      field: (context, picker) => ValidatedTextField<DateTime>(
        value: currentValue,
        mixed: mixed,
        readOnly: !editable,
        enabled: enabled,
        statesController: statesController,
        display: display,
        format: FieldFormat.by(
          name: parts.label,
          check: validator,
          write: write,
          read: (draft) => draft.parseEditorDateTime(
            current: pickerValue,
            includeDate: parts.hasDate,
            includeTime: parts.hasTime,
          ),
          entry: TextEntry(
            selectsAll: selectsAll,
            formatters: [
              FilteringTextInputFormatter.allow(RegExp("[0-9: -]")),
              LengthLimitingTextInputFormatter(format.length),
            ],
          ),
        ),
        onChanged: onChanged,
        onCleared: onCleared,
        events: FieldEvents(onCommitted: onDone),
        keys: FieldKeys(
          standing: [
            if (enabled && currentValue != null)
              ActionShortcut(
                command: ItemCommands.copy,
                label: "Copy Value",
                priority: 1000,
                onInvoke: (_) => copyValue(),
              ),
            if (enabled && showPicker)
              ActionShortcut(
                command: FieldCommands.togglePicker,
                label: picker.isOpen ? "Close Picker" : "Open Picker",
                description: picker.isOpen
                    ? "Close the date and time picker"
                    : "Open the date and time picker",
                priority: 1001,
                onInvoke: (_) => picker.toggle(),
              ),
          ],
        ),
        look: look.copyWith(
          hint: mixed ? "Multiple values" : look.hint ?? format,
          help: !mixed && currentValue == null
              ? "This value is Unfilled"
              : null,
          trailing: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...look.trailing,
                if (!readOnly && showPicker)
                  Button.icon(
                    focusNode: picker.button,
                    label: picker.isOpen ? "Close picker" : "Open picker",
                    command: FieldCommands.togglePicker,
                    size: ButtonSize.small,
                    icon: Icones(
                      parts.hasDate
                          ? MaterialSymbols.calendar_month_rounded
                          : MaterialSymbols.schedule_rounded,
                    ),
                    onPressed: enabled ? picker.toggle : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
