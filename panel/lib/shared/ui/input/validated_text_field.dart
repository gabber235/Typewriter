import "package:typewriter_panel/typewriter_panel.dart";

class _State {
  const _State();
}

const _Initial _initial = _Initial();

class _Initial extends _State {
  const _Initial();
}

class _Invalid extends _State {
  const _Invalid(this.message);

  final String message;
}

class _Valid<T> extends _State {
  const _Valid(this.value);

  final T value;
}

/// Tells what is wrong with a field somewhere else than below it.
class ProblemReport {
  const ProblemReport({required this.identity, required this.onChanged});

  /// Another one of these starts over, with nothing told yet.
  final Object? identity;
  final ValueChanged<String?> onChanged;
}

/// Edits a value through a text representation while retaining the last
/// valid value during invalid drafts.
///
/// [format] says how the value is written and read. Invalid input is explained
/// locally, once a [Complaint] allows it, and is not sent to [onChanged]. Set
/// [mixed] when selected owners have differing values; a null value without
/// mixed is empty. The first valid edit of a mixed selection replaces the
/// selected values. Supply [onCleared] to allow empty text to remove the value.
/// Invalid partial input remains local while the bound value stays unchanged.
/// External bound changes replace the text and reset validation. Echoes of this
/// field's own valid edits retain the focused buffer and its current spelling.
class ValidatedTextField<T> extends HookWidget {
  const ValidatedTextField({
    required this.value,
    required this.format,
    this.mixed = false,
    this.display,
    this.onChanged,
    this.onCleared,
    this.onDone,
    this.controller,
    this.inputFieldController,
    this.statesController,
    this.look = const FieldLook(),
    this.keys = const FieldKeys(),
    this.events = const FieldEvents(),
    this.problems,
    this.readOnly = false,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    super.key,
  }) : assert(!mixed || value == null);

  final T? value;
  final FieldFormat<T> format;
  final bool mixed;

  /// What the field shows while nobody types, where that differs from the text
  /// to edit.
  final String Function(T)? display;

  /// Called when an edited draft parses and validates successfully.
  final ValueChanged<T>? onChanged;

  /// Allows empty text to remove the value instead of being an invalid draft.
  /// Other invalid text retains the last valid value. Called when text changes
  /// to empty, including whitespace, rather than again on submit or blur.
  final VoidCallback? onCleared;

  /// Called with a valid value when typing ends.
  final ValueChanged<T>? onDone;
  final TextEditingController? controller;
  final InputFieldController? inputFieldController;
  final WidgetStatesController? statesController;

  /// The words, icons and shape around the text.
  final FieldLook look;
  final FieldKeys keys;
  final FieldEvents events;

  /// Takes the problems of the text, which then do not show below the field.
  final ProblemReport? problems;
  final bool readOnly;
  final bool enabled;

  /// The name assistive technology reads for the text input itself.
  final String? semanticLabel;

  /// What assistive technology reads after [semanticLabel].
  final String? semanticHint;

  _State _parse(String text) {
    if (_clears(text)) return _initial;
    try {
      final value = format.read(text);
      final message = format.check(value);
      return message == null ? _Valid(value) : _Invalid(message);
    } on FormatException catch (e) {
      final message = e.message.trim();
      return _Invalid(
        message.isNotEmpty ? message : "Invalid ${format.name}: $text",
      );
    }
  }

  bool _clears(String text) => onCleared != null && text.trim().isEmpty;

  T? _updateState(String text, ValueNotifier<_State> state) {
    final parsed = _parse(text);
    state.value = parsed;
    if (parsed is _Valid) return parsed.value;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ownController = useInputFieldController();
    final inputs = inputFieldController ?? ownController;
    final focus = inputs.inputFocusNode;
    final state = useState<_State>(_initial);
    final complaint = useComplaint();
    final focused = useState(focus.hasFocus);
    useFocusedChange(focus, ({required hasFocus}) {
      focused.value = hasFocus;
    });
    final ownValue = useRef<T?>(null);
    final hasOwnValue = useRef(false);
    final ownCandidates = useRef(<T>[]);
    final observedValue = useRef(value);
    final observedOwnEcho = useRef(false);

    final current = value;
    final formattedValue = current == null ? null : format.write(current);
    if (current != observedValue.value) {
      final acknowledged = ownCandidates.value.indexWhere(
        (candidate) => candidate == current,
      );
      observedOwnEcho.value =
          acknowledged >= 0 || hasOwnValue.value && current == ownValue.value;
      if (acknowledged >= 0) {
        ownCandidates.value.removeRange(0, acknowledged + 1);
      } else if (!observedOwnEcho.value) {
        ownCandidates.value.clear();
      }
      observedValue.value = current;
    }
    final ownEcho =
        observedOwnEcho.value || hasOwnValue.value && current == ownValue.value;

    useEffect(() {
      state.value = _initial;
      complaint.forget();
      return null;
    }, [focus, if (ownEcho) null else formattedValue]);

    final problem = complaint.shown(state.value.cast<_Invalid>()?.message);
    final report = useRef(problems)..value = problems;
    useEffect(() {
      var active = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active && context.mounted) report.value?.onChanged(problem);
      });
      return () => active = false;
    }, [problem, problems?.identity]);

    final shownText = state.value is _Invalid || current == null
        ? null
        : display?.call(current);
    final ownText = useTextEditingController(text: shownText ?? formattedValue);
    final text = controller ?? ownText;

    void changed(String draft) {
      if (_clears(draft)) {
        state.value = _initial;
        complaint.typed(wrong: false);
        onCleared!();
        return;
      }
      final value = _updateState(draft, state);
      complaint.typed(wrong: state.value is _Invalid);
      if (value == null) return;
      ownValue.value = value;
      hasOwnValue.value = true;
      ownCandidates.value.add(value);
      onChanged?.call(value);
    }

    final base = mixed ? look.forMixedValue : look;
    return EditorTextField(
      inputFieldController: inputs,
      statesController: statesController,
      controller: text,
      text: state.value is _Invalid || (focus.hasFocus && ownEcho)
          ? null
          : formattedValue ?? "",
      displayText: shownText,
      entry: format.entry,
      look: base.copyWith(
        hint: base.hint ?? format.hint,
        help: focused.value && current != null
            ? format.explain(current) ?? base.help
            : base.help,
        error: problems == null ? problem ?? base.error : base.error,
      ),
      readOnly: readOnly,
      enabled: enabled,
      keys: FieldKeys(
        always: keys.always,
        standing: keys.standing,
        typing: [
          if (format.steps && enabled && !readOnly)
            ActionShortcut.direction(
              command: FieldCommands.stepNumber,
              priority: 0,
              onDirection: (_, direction) {
                final next = format.step(
                  text.value,
                  direction == TraversalDirection.up ? 1 : -1,
                );
                if (next == null) return;
                text.value = next;
                changed(next.text);
              },
            ),
          ...keys.typing,
        ],
      ),
      events: events,
      onChanged: changed,
      onDone: (draft) {
        final value = _updateState(draft, state);
        complaint.tell();
        if (value != null) onDone?.call(value);
      },
      onSubmitted: (draft) {
        _updateState(draft, state);
        complaint.tell();
      },
      semanticLabel: semanticLabel,
      semanticHint: semanticHint,
    );
  }
}
