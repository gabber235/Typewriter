import "package:typewriter_panel/typewriter_panel.dart";

/// Selects which focus boundary receives focus when the field is built.
enum EditorTextFieldAutoFocus { none, textField }

/// Provides the shared text editing behavior used by presentation controls.
///
/// The optional surrounding focus boundary lets keyboard actions address the
/// field and its container separately. Completion callbacks run when editing
/// ends, while [onEditingComplete] can override the default focus transfer.
class EditorTextField extends HookWidget {
  const EditorTextField({
    this.focusNode,
    this.inputFieldController,
    this.statesController,
    this.autofocus = EditorTextFieldAutoFocus.none,
    this.controller,
    this.text,
    this.validator,
    this.onChanged,
    this.onDone,
    this.onCommittedDone,
    this.onEditingComplete,
    this.onSubmitted,
    this.actions,
    this.textFieldActions,
    this.surroundingActions,
    this.style,
    this.inputFormatters,
    this.keyboardType = TextInputType.text,
    this.textCapitalization = TextCapitalization.none,
    this.enableSuggestions = true,
    this.obscureText = false,
    this.maxLength,
    this.maxLengthEnforcement,
    this.look = const FieldLook(),
    this.displayText,
    this.singleLine = true,
    this.minLines,
    this.maxLines,
    this.textAlign = TextAlign.start,
    this.readOnly = false,
    this.enabled = true,
    this.selectAllOnFocus,
    this.onInputFocus,
    this.onDismiss,
    this.semanticLabel,
    this.semanticHint,
    super.key,
  }) : super();
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final InputFieldController? inputFieldController;
  final WidgetStatesController? statesController;

  /// Determines whether the field or its surrounding focus boundary receives
  /// focus automatically when built.
  final EditorTextFieldAutoFocus autofocus;

  /// The initial text to display in the field. If provided, it will be used to
  /// initialise the internal [TextEditingController] when no external controller
  /// is supplied. Subsequent updates are handled via the `text` parameter in the
  /// widget's build method.
  final String? text;

  /// Says what is wrong with the text, or null. A [Form] around the field asks
  /// too; without one the field tells it itself, see [Complaint].
  final FormFieldValidator<String>? validator;

  /// Called any time the text changes.
  final ValueChanged<String>? onChanged;

  /// Called when the user is done editing, either by pressing done or losing
  /// focus.
  final ValueChanged<String>? onDone;

  /// Receives the exact editor buffer once focus leaves and composition ends.
  /// Display text is never passed to this callback.
  final ValueChanged<TextEditingValue>? onCommittedDone;

  /// Called when editing completes to control the next focus transition.
  /// Prefer [onDone] or [onSubmitted] when only the value needs handling. If
  /// null, focus moves to the surrounding focus node.
  final VoidCallback? onEditingComplete;

  /// Called when the user presses done.
  final ValueChanged<String>? onSubmitted;

  /// Actions available while either focus boundary is active.
  final List<ActionShortcut>? actions;

  /// Actions available while the text field has focus.
  final List<ActionShortcut>? textFieldActions;

  /// Actions available while the surrounding focus boundary has focus.
  final List<ActionShortcut>? surroundingActions;

  final TextStyle? style;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputType keyboardType;
  final TextCapitalization textCapitalization;
  final bool enableSuggestions;
  final bool obscureText;
  final int? maxLength;
  final MaxLengthEnforcement? maxLengthEnforcement;
  final String? displayText;

  /// The words, icons and shape around the text.
  final FieldLook look;
  final bool singleLine;
  final int? minLines;
  final int? maxLines;
  final TextAlign textAlign;
  final bool enabled;
  final bool readOnly;

  /// Whether going in selects the text, so that typing replaces it. For a value
  /// people replace as a whole, such as a number. Not unless told otherwise.
  final bool? selectAllOnFocus;
  final VoidCallback? onInputFocus;
  final VoidCallback? onDismiss;

  /// The name assistive technology reads for the text input itself, for a
  /// field whose visible label sits outside it.
  final String? semanticLabel;

  /// What assistive technology reads after [semanticLabel], such as the
  /// field's description.
  final String? semanticHint;

  static const _copiedShows = Duration(milliseconds: 1600);

  @override
  Widget build(BuildContext context) {
    final effectiveMaxLines = maxLines ?? (singleLine ? 1 : null);
    final isSingleLine = effectiveMaxLines == 1;
    final selectAllOnFocus = this.selectAllOnFocus ?? false;
    final controller = this.controller ?? useTextEditingController(text: text);
    final defaultInputFieldController = useInputFieldController(
      inputFocusNode: this.focusNode,
      inputDebugLabel: "EditorTextField",
      surroundingDebugLabel: "Surrounding focus node",
    );
    final inputFieldController =
        this.inputFieldController ?? defaultInputFieldController;
    final focusNode = inputFieldController.inputFocusNode;
    final surroundingFocusNode = inputFieldController.surroundingFocusNode;
    final ownTextChanges = useRef(<String>[]);
    final observedText = useRef(text);
    var ownTextEcho = false;
    if (text != observedText.value && text != null) {
      final acknowledged = ownTextChanges.value.indexOf(text!);
      ownTextEcho = acknowledged >= 0;
      if (acknowledged >= 0) {
        ownTextChanges.value.removeRange(0, acknowledged + 1);
      } else {
        ownTextChanges.value.clear();
      }
      observedText.value = text;
    }
    final pendingCompletion = useRef(false);
    final active = useRef(true);
    useEffect(() {
      active.value = true;
      return () => active.value = false;
    }, const []);
    void completeCommittedInput() {
      if (!active.value || !pendingCompletion.value || focusNode.hasFocus) {
        return;
      }
      final value = controller.value;
      if (value.composing.isValid && !value.composing.isCollapsed) return;
      pendingCompletion.value = false;
      onCommittedDone?.call(value);
    }

    useEffect(() {
      controller.addListener(completeCommittedInput);
      return () => controller.removeListener(completeCommittedInput);
    }, [controller, focusNode, onCommittedDone]);

    useEffect(() {
      if (!focusNode.hasPrimaryFocus) return null;
      // Typing on from another field replaces the value, like in every form.
      final travelled = inputFieldController.takeTravelled();
      if (!selectAllOnFocus && !(travelled && isSingleLine)) return null;
      var active = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!active || !focusNode.hasPrimaryFocus) return;
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      });
      return () => active = false;
    }, [controller, focusNode.hasPrimaryFocus, selectAllOnFocus]);

    // Own edits already match the controller. Shared changes replace bound text
    // while preserving the selection, including when this field has focus.
    useEffect(() {
      final composing = controller.value.composing;
      final editing =
          focusNode.hasFocus || (composing.isValid && !composing.isCollapsed);
      final pendingOwnDraft = ownTextChanges.value.isNotEmpty;
      final visibleText = pendingOwnDraft || ownTextEcho && editing
          ? null
          : editing
          ? text
          : displayText ?? text;
      if (visibleText != null && controller.text != visibleText) {
        final selection = controller.selection;
        controller.value = TextEditingValue(
          text: visibleText,
          selection: selection.isValid
              ? TextSelection(
                  baseOffset: selection.baseOffset.clamp(0, visibleText.length),
                  extentOffset: selection.extentOffset.clamp(
                    0,
                    visibleText.length,
                  ),
                )
              : TextSelection.collapsed(offset: visibleText.length),
        );
      }
      return null;
    }, [text, displayText, focusNode.hasFocus]);

    final previousFocus = useState(focusNode.hasFocus);
    useFocusedChange(focusNode, ({required hasFocus}) {
      final hadFocus = previousFocus.value;
      if (!hadFocus && hasFocus) {
        pendingCompletion.value = false;
        if (text != null && ownTextChanges.value.isEmpty) {
          controller.text = text!;
        }
      } else if (hadFocus && !hasFocus) {
        if (active.value) {
          onDone?.call(controller.text);
          pendingCompletion.value = true;
          completeCommittedInput();
        }
      }
      previousFocus.value = hasFocus;
    }, [text]);

    final copied = useState(false);
    useEffect(() {
      if (!copied.value) return null;
      final over = Timer(_copiedShows, () => copied.value = false);
      return over.cancel;
    }, [copied.value]);
    void copy() {
      unawaited(Clipboard.setData(ClipboardData(text: controller.text)));
      copied.value = true;
    }

    final states = statesController;
    final invalid = useState<String?>(null);
    final error = look.error ?? invalid.value;
    useEffect(() {
      states?.update(WidgetState.error, error != null);
      return null;
    }, [states, error != null]);

    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyMedium!.merge(style);
    final hintStyle = textStyle
        .copyWith(
          color: context.colors.contentSecondary.withValues(alpha: 0.75),
        )
        .merge(look.hintStyle);
    final padding =
        look.padding ??
        EdgeInsets.only(
          left: look.leading == null ? 11 : 9,
          right: look.trailing == null ? 11 : 6,
          top: look.compact ? context.spacing.space1 : context.spacing.space2,
          bottom: look.compact
              ? context.spacing.space1
              : context.spacing.space2,
        );
    final shownLook = look.copyWith(
      error: error,
      help: copied.value ? "Copied" : look.help,
    );

    return InputFieldContainer(
      controller: inputFieldController,
      look: shownLook,
      enabled: enabled,
      readOnly: readOnly,
      travels: enabled && !readOnly,
      actions: actions,
      inputActions: textFieldActions,
      surroundingActions: [
        // There is no text to select in a field nobody can go into.
        if (readOnly && enabled)
          ActionShortcut(
            command: ItemCommands.copy,
            label: "Copy",
            priority: 100,
            onInvoke: (_) => copy(),
          ),
        ...?surroundingActions,
      ],
      onInputFocus: onInputFocus,
      onDismiss: onDismiss,
      count: maxLength == null || !focusNode.hasFocus
          ? null
          : "${controller.text.characters.length}/$maxLength",
      // A named field is its own node, so nearby text such as a section
      // title never merges into what it announces.
      child: Semantics(
        container: semanticLabel != null,
        label: semanticLabel,
        hint: semanticHint,
        child: _FormValue(
          controller: controller,
          validator: validator,
          focusNode: focusNode,
          onError: (message) => invalid.value = message,
          child: TextField(
            statesController: states,
            focusNode: focusNode,
            autofocus: autofocus == EditorTextFieldAutoFocus.textField,
            controller: controller,
            onEditingComplete:
                onEditingComplete ?? surroundingFocusNode.requestFocus,
            onSubmitted: onSubmitted,
            onChanged: (draft) {
              ownTextChanges.value.add(draft);
              onChanged?.call(draft);
            },
            style: textStyle,
            cursorColor: error == null ? null : context.colors.danger,
            textCapitalization: textCapitalization,
            enableSuggestions: enableSuggestions,
            obscureText: obscureText,
            maxLength: maxLength,
            maxLengthEnforcement: maxLengthEnforcement,
            textInputAction: isSingleLine
                ? TextInputAction.done
                : TextInputAction.newline,
            textAlign: textAlign,
            minLines: minLines,
            maxLines: effectiveMaxLines,
            keyboardType: isSingleLine ? keyboardType : TextInputType.multiline,
            enabled: enabled,
            readOnly: readOnly,
            // Someone may be typing while it becomes read only, such as during
            // a conflict. They keep their place.
            canRequestFocus: !readOnly || focusNode.hasFocus,
            onTap: readOnly ? surroundingFocusNode.requestFocus : null,
            // The effect above does that. Flutter would select again whenever
            // anything about the focus node changes, such as when Tab starts
            // to carry the typing on, and so replace every letter by the next.
            selectAllOnFocus: false,
            inputFormatters: [
              if (isSingleLine) FilteringTextInputFormatter.singleLineFormatter,
              ...?inputFormatters,
            ],
            // The frame draws everything but the hint, which the text field
            // has to lay out along with the text.
            decoration: InputDecoration(
              hintText: look.hint,
              hintStyle: hintStyle,
              counterText: "",
              isCollapsed: true,
              filled: false,
              contentPadding: padding,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
            ),
          ),
        ),
      ),
    );
  }
}

/// Checks the text of a field, by itself and for a [Form] around it.
class _FormValue extends HookWidget {
  const _FormValue({
    required this.controller,
    required this.validator,
    required this.focusNode,
    required this.onError,
    required this.child,
  });

  final TextEditingController controller;
  final FormFieldValidator<String>? validator;
  final FocusNode focusNode;
  final ValueChanged<String?> onError;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final validator = this.validator;
    final reported = useRef<String?>(null);
    final complaint = useComplaint();
    final edited = useRef(false);
    final field = useMemoized(GlobalKey<FormFieldState<String>>.new);
    useEffect(() {
      void changed() {
        final state = field.currentState;
        if (state == null || state.value == controller.text) return;
        state.didChange(controller.text);
        if (!focusNode.hasFocus) return;
        edited.value = true;
        complaint.typed(wrong: validator?.call(controller.text) != null);
        // A problem disappears as soon as the text no longer has it.
        if (state.hasError) state.validate();
      }

      controller.addListener(changed);
      return () => controller.removeListener(changed);
    }, [controller, focusNode, validator]);
    useFocusedChange(focusNode, ({required hasFocus}) {
      // Passing through an empty field is no mistake yet.
      if (!hasFocus && edited.value) complaint.tell();
    });
    if (validator == null) return child;
    return FormField<String>(
      key: field,
      initialValue: controller.text,
      validator: (_) => validator(controller.text),
      builder: (state) {
        final message =
            state.errorText ?? complaint.shown(validator(controller.text));
        if (message != reported.value) {
          reported.value = message;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) onError(message);
          });
        }
        return child;
      },
    );
  }
}
