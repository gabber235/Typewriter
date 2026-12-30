// The bare field everything else in the panel is kept from, to draw our own.
import "package:material_ui/material_ui.dart" show TextField;
import "package:typewriter_panel/typewriter_panel.dart";

/// Edits text in the frame every field shares.
///
/// Each part of it is a thing of its own that goes with every other: [entry]
/// says how the text is typed, [look] what stands around it, [keys] what the
/// keyboard does, and [events] tells what a person does besides changing the
/// text. For a value that is not text, see [ValidatedTextField].
class EditorTextField extends HookWidget {
  const EditorTextField({
    this.text,
    this.displayText,
    this.controller,
    this.inputFieldController,
    this.statesController,
    this.autofocus = false,
    this.entry = const TextEntry(),
    this.look = const FieldLook(),
    this.keys = const FieldKeys(),
    this.events = const FieldEvents(),
    this.validator,
    this.onChanged,
    this.onDone,
    this.onSubmitted,
    this.enabled = true,
    this.readOnly = false,
    this.semanticLabel,
    this.semanticHint,
    super.key,
  });

  /// The text to edit. Another text replaces what the field holds, unless it is
  /// what a person just typed here.
  final String? text;

  /// Shows instead of [text] while nobody types.
  final String? displayText;
  final TextEditingController? controller;
  final InputFieldController? inputFieldController;
  final WidgetStatesController? statesController;

  /// Whether typing starts here as soon as the field is on screen.
  final bool autofocus;
  final TextEntry entry;

  /// The words, icons and shape around the text.
  final FieldLook look;
  final FieldKeys keys;
  final FieldEvents events;

  /// Says what is wrong with the text, or null. A [Form] around the field asks
  /// too; without one the field tells it itself, see [Complaint].
  final FormFieldValidator<String>? validator;

  /// Called any time the text changes.
  final ValueChanged<String>? onChanged;

  /// Called with the text when typing ends.
  final ValueChanged<String>? onDone;

  /// Called when a person presses Enter.
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final bool readOnly;

  /// The name assistive technology reads for the text input itself, for a
  /// field whose visible label sits outside it.
  final String? semanticLabel;

  /// What assistive technology reads after [semanticLabel], such as the
  /// field's description.
  final String? semanticHint;

  static const _copiedShows = Duration(milliseconds: 1600);

  /// How far one long line grows the field before it scrolls.
  static const _mostWrappedLines = 8;

  @override
  Widget build(BuildContext context) {
    final isSingleLine = entry.maxLines == 1;
    final wraps = isSingleLine && entry.wraps && !entry.hidden;
    final controller =
        this.controller ?? useTextEditingController(text: displayText ?? text);
    final defaultInputFieldController = useInputFieldController(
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
      events.onCommitted?.call(value);
    }

    useEffect(() {
      controller.addListener(completeCommittedInput);
      return () => controller.removeListener(completeCommittedInput);
    }, [controller, focusNode, events.onCommitted]);

    useEffect(() {
      if (!focusNode.hasPrimaryFocus) return null;
      // Typing on from another field replaces the value, like in every form.
      final travelled = inputFieldController.takeTravelled();
      if (!entry.selectsAll && !(travelled && isSingleLine)) return null;
      var active = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!active || !focusNode.hasPrimaryFocus) return;
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      });
      return () => active = false;
    }, [controller, focusNode.hasPrimaryFocus, entry.selectsAll]);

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
          events.onLeave?.call();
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
    final shape = look.shape;
    final textStyle = theme.textTheme.bodyMedium!.merge(shape.text);
    final hintStyle = textStyle
        .copyWith(
          color: context.colors.contentSecondary.withValues(alpha: 0.75),
        )
        .merge(shape.hint);
    final padding =
        shape.padding ??
        EdgeInsets.only(
          left: look.leading == null ? 11 : 9,
          right: look.trailing.isEmpty ? 11 : 6,
          top: shape.compact ? context.spacing.space1 : context.spacing.space2,
          bottom: shape.compact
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
      keys: FieldKeys(
        always: keys.always,
        typing: keys.typing,
        standing: [
          // There is no text to select in a field nobody can go into.
          if (readOnly && enabled)
            ActionShortcut(
              command: ItemCommands.copy,
              label: "Copy",
              priority: 100,
              onInvoke: (_) => copy(),
            ),
          ...keys.standing,
        ],
      ),
      onInputFocus: events.onEnter,
      onDismiss: events.onDismiss,
      count: entry.limit == null || !focusNode.hasFocus
          ? null
          : "${controller.text.characters.length}/${entry.limit}",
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
          child: _CopiesAs(
            controller: controller,
            copied: entry.copied,
            child: TextField(
              contextMenuBuilder: entry.copied == null
                  ? _systemMenu
                  : _CopiesAs.menu,
              statesController: states,
              focusNode: focusNode,
              autofocus: autofocus,
              controller: controller,
              onEditingComplete:
                  events.onEditingComplete ?? surroundingFocusNode.requestFocus,
              onSubmitted: onSubmitted,
              onChanged: (draft) {
                inputFieldController.typed();
                ownTextChanges.value.add(draft);
                onChanged?.call(draft);
              },
              style: textStyle,
              cursorColor: error == null ? null : context.colors.danger,
              textCapitalization: entry.capitalization,
              enableSuggestions: entry.suggestions,
              obscureText: entry.hidden,
              maxLength: entry.limit,
              maxLengthEnforcement: entry.limitEnforcement,
              textInputAction: isSingleLine
                  ? TextInputAction.done
                  : TextInputAction.newline,
              textAlign: shape.align,
              minLines: wraps ? 1 : entry.minLines,
              maxLines: wraps ? _mostWrappedLines : entry.maxLines,
              keyboardType: isSingleLine
                  ? entry.keyboard
                  : TextInputType.multiline,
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
                if (isSingleLine)
                  FilteringTextInputFormatter.singleLineFormatter,
                ...entry.formatters,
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
      ),
    );
  }

  static Widget _systemMenu(BuildContext context, EditableTextState field) =>
      AdaptiveTextSelectionToolbar.editableText(editableTextState: field);
}

/// Puts what [copied] makes of the selected text on the clipboard, instead of
/// the text itself, when a person copies or cuts it.
class _CopiesAs extends StatelessWidget {
  const _CopiesAs({
    required this.controller,
    required this.copied,
    required this.child,
  });

  final TextEditingController controller;
  final String Function(String part)? copied;
  final Widget child;

  static Widget menu(BuildContext context, EditableTextState field) {
    void copy(CopySelectionTextIntent intent) {
      Actions.maybeInvoke(field.context, intent);
      field.hideToolbar();
    }

    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: [
        for (final item in field.contextMenuButtonItems)
          switch (item.type) {
            ContextMenuButtonType.copy => item.copyWith(
              onPressed: () => copy(CopySelectionTextIntent.copy),
            ),
            ContextMenuButtonType.cut => item.copyWith(
              onPressed: () => copy(
                const CopySelectionTextIntent.cut(
                  SelectionChangedCause.toolbar,
                ),
              ),
            ),
            _ => item,
          },
      ],
    );
  }

  @override
  Widget build(BuildContext context) => switch (copied) {
    null => child,
    final copied => Actions(
      actions: {
        CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
          onInvoke: (intent) {
            final TextEditingValue(:text, :selection) = controller.value;
            if (!selection.isValid || selection.isCollapsed) return null;
            final part = copied(selection.textInside(text));
            unawaited(Clipboard.setData(ClipboardData(text: part)));
            if (!intent.collapseSelection) return null;
            controller.value = TextEditingValue(
              text: selection.textBefore(text) + selection.textAfter(text),
              selection: TextSelection.collapsed(offset: selection.start),
            );
            return null;
          },
        ),
      },
      child: child,
    ),
  };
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
