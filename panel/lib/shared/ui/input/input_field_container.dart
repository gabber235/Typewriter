import "package:typewriter_panel/typewriter_panel.dart";

/// Coordinates the inner and surrounding focus nodes used by an input field.
///
/// The creator must dispose the controller. The default constructor owns both
/// nodes; [InputFieldController.fromInputFocusNode] borrows the input node and
/// owns only the surrounding node.
class InputFieldController {
  InputFieldController({String? inputDebugLabel, String? surroundingDebugLabel})
    : this._(
        inputFocusNode: FocusNode(debugLabel: inputDebugLabel),
        surroundingFocusNode: FocusNode(
          debugLabel: surroundingDebugLabel ?? "SurroundingInputFieldContainer",
          descendantsAreTraversable: false,
        ),
        ownsInputFocusNode: true,
        ownsSurroundingFocusNode: true,
      );

  InputFieldController.fromInputFocusNode(
    FocusNode inputFocusNode, {
    String? surroundingDebugLabel,
  }) : this._(
         inputFocusNode: inputFocusNode,
         surroundingFocusNode: FocusNode(
           debugLabel:
               surroundingDebugLabel ?? "SurroundingInputFieldContainer",
           descendantsAreTraversable: false,
         ),
         ownsInputFocusNode: false,
         ownsSurroundingFocusNode: true,
       );

  InputFieldController._({
    required this.inputFocusNode,
    required this.surroundingFocusNode,
    required this._ownsInputFocusNode,
    required this._ownsSurroundingFocusNode,
  });

  /// Focus node of the inner input widget.
  final FocusNode inputFocusNode;

  /// Focus node of the surrounding input container.
  final FocusNode surroundingFocusNode;

  /// Whether typing began here with [BeginTypingIntent] and nothing was typed
  /// since. Such a field holds nothing a person did, so it has nothing wrong
  /// to tell and nothing of its own to undo.
  ValueListenable<bool> get awaitsFirstLetter => _awaitsFirstLetter;
  final _awaitsFirstLetter = ValueNotifier(false);

  /// Tells that a person changed what the field holds.
  void typed() => _awaitsFirstLetter.value = false;

  VoidCallback? _endInteraction;
  VoidCallback? _beginInteraction;

  final bool _ownsInputFocusNode;
  final bool _ownsSurroundingFocusNode;

  void requestInputFocus() => inputFocusNode.requestFocus();

  void requestSurroundingFocus() => surroundingFocusNode.requestFocus();

  void beginInteraction() => _beginInteraction?.call();

  void endInteraction() => _endInteraction?.call();

  /// Whether typing came here from the field before this one, with the key that
  /// goes to the next field. Asking it answers once.
  bool takeTravelled() {
    final travelled = _travelled;
    _travelled = false;
    return travelled;
  }

  bool _travelled = false;

  void dispose() {
    _awaitsFirstLetter.dispose();
    if (_ownsInputFocusNode) inputFocusNode.dispose();
    if (_ownsSurroundingFocusNode) surroundingFocusNode.dispose();
  }
}

/// The frame of every field: the well a value lies in, its icons and what it
/// says below it.
///
/// A field has two levels for the keyboard. Moving through the panel only
/// *stands* on it: a ring shows where you are, and letters keep moving you.
/// Enter goes in, the well sinks, and letters belong to the field until Enter
/// or Escape. A click goes in at once. A field that is [readOnly] is only stood
/// on, since there is nothing to do inside. Going to the next field while typing
/// keeps typing there when that field [travels] too.
class InputFieldContainer extends HookConsumerWidget {
  const InputFieldContainer({
    required this.controller,
    required this.child,
    this.look = const FieldLook(),
    this.enabled = true,
    this.readOnly = false,
    this.travels = false,
    this.count,
    this.keys = const FieldKeys(),
    this.onInputFocus,
    this.onDismiss,
    super.key,
  });

  /// Coordinates the focus nodes; its creator retains disposal responsibility.
  final InputFieldController controller;

  /// The input itself, without any decoration of its own.
  final Widget child;
  final FieldLook look;
  final bool enabled;
  final bool readOnly;

  /// Whether typing goes on here when a person leaves another field for this
  /// one with the key for the next field.
  final bool travels;

  /// How much of the allowed length is used.
  final String? count;

  final FieldKeys keys;

  /// Called when the input is focused.
  final VoidCallback? onInputFocus;

  /// Called when a dismiss intent is handled while the input is focused.
  /// Dismissing leaves the field but keeps what was typed.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inputFocusNode = controller.inputFocusNode;
    final surroundingNode = controller.surroundingFocusNode;

    useListenable(surroundingNode);
    useListenable(inputFocusNode);

    final id = useMemoized(() => uuid.v4());
    final modeCoordinator = ref.read(inputFieldModeCoordinatorProvider);

    useEffect(() {
      void beginInteraction() {
        modeCoordinator.begin(id);
      }

      void endInteraction() {
        modeCoordinator.end(id);
      }

      final unregister = modeCoordinator.register(
        id: id,
        inputFocusNode: inputFocusNode,
        surroundingFocusNode: surroundingNode,
        onInputFocus: onInputFocus,
        onTravelled: travels ? () => controller._travelled = true : null,
      );
      controller._beginInteraction = beginInteraction;
      controller._endInteraction = endInteraction;

      return () {
        if (controller._beginInteraction == beginInteraction) {
          controller._beginInteraction = null;
        }
        if (controller._endInteraction == endInteraction) {
          controller._endInteraction = null;
        }
        unregister();
      };
    }, [controller, id, modeCoordinator, onInputFocus, travels]);

    final awaitsFirstLetter = useValueListenable(controller.awaitsFirstLetter);
    useEffect(() {
      void tell() {
        if (!context.mounted) return;
        AwaitsFirstLetter(controller.awaitsFirstLetter.value).dispatch(context);
      }

      var wasTyping = inputFocusNode.hasFocus;
      void follow() {
        final typing = inputFocusNode.hasFocus;
        if (wasTyping && !typing) controller._awaitsFirstLetter.value = false;
        wasTyping = typing;
      }

      controller.awaitsFirstLetter.addListener(tell);
      inputFocusNode.addListener(follow);
      return () {
        controller.awaitsFirstLetter.removeListener(tell);
        inputFocusNode.removeListener(follow);
      };
    }, [controller]);

    final typing = inputFocusNode.hasPrimaryFocus;
    return Actions(
      actions: {
        ActivateIntent: _BeginInputAction(
          surroundingNode: surroundingNode,
          goesIn: !readOnly,
          onBegin: () => modeCoordinator.begin(id),
        ),
        if (enabled && !readOnly)
          BeginTypingIntent: CallbackAction<BeginTypingIntent>(
            onInvoke: (_) {
              modeCoordinator.begin(id);
              controller._awaitsFirstLetter.value = true;
              return null;
            },
          ),
        if (awaitsFirstLetter)
          UndoTextIntent: CallbackAction<UndoTextIntent>(
            onInvoke: (_) =>
                Actions.maybeInvoke(context, const UndoLastChangeIntent()),
          ),
      },
      child: ManagedActionSet(
        shortcuts: [
          if (surroundingNode.hasPrimaryFocus) ...[
            if (enabled && !readOnly)
              ActionShortcut(
                command: ItemCommands.activate,
                label: "Focus Input",
                priority: 100,
              ),
            ...keys.standing,
            ...keys.always,
          ],
        ],
        child: Focus(
          focusNode: surroundingNode,
          debugLabel: "SurroundingInputFieldContainer",
          descendantsAreTraversable: false,
          includeSemantics: false,
          // The surrounding stop reads as focused like the Focus widget
          // reports it, but a screen reader that focuses the field means
          // to edit it, so its focus action reaches the inner input.
          child: Semantics(
            focusable: surroundingNode.canRequestFocus,
            focused: surroundingNode.canRequestFocus
                ? surroundingNode.hasPrimaryFocus
                : null,
            onFocus:
                defaultTargetPlatform != TargetPlatform.iOS &&
                    inputFocusNode.canRequestFocus
                ? inputFocusNode.requestFocus
                : null,
            child: Actions(
              actions: {
                if (typing) ...{
                  DismissIntent: CallbackAction<DismissIntent>(
                    onInvoke: (intent) {
                      onDismiss?.call();
                      modeCoordinator.end(id);
                      return null;
                    },
                  ),
                  if (travels) ...{
                    NextFocusIntent: CallbackAction<NextFocusIntent>(
                      onInvoke: (_) =>
                          modeCoordinator.travel(inputFocusNode.nextFocus),
                    ),
                    PreviousFocusIntent: CallbackAction<PreviousFocusIntent>(
                      onInvoke: (_) =>
                          modeCoordinator.travel(inputFocusNode.previousFocus),
                    ),
                  },
                },
              },
              child: ManagedActionSet(
                shortcuts: [
                  if (typing) ...[...keys.typing, ...keys.always],
                ],
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FieldFrame(
                      look: look,
                      typing: inputFocusNode.hasFocus,
                      standing: surroundingNode.hasPrimaryFocus,
                      enabled: enabled,
                      readOnly: readOnly,
                      onEnter: readOnly
                          ? surroundingNode.requestFocus
                          : inputFocusNode.requestFocus,
                      child: child,
                    ),
                    FieldMessage(look: look, count: count, enabled: enabled),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldFrame extends StatelessWidget {
  const _FieldFrame({
    required this.look,
    required this.typing,
    required this.standing,
    required this.enabled,
    required this.readOnly,
    required this.onEnter,
    required this.child,
  });

  final FieldLook look;
  final bool typing;
  final bool standing;
  final bool enabled;
  final bool readOnly;
  final VoidCallback onEnter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = look.shape;
    final wrong = look.error != null;
    final iconColor = wrong
        ? colors.contentDanger
        : typing || standing
        ? colors.contentPrimary
        : colors.contentSecondary;
    final inset =
        look.shape.padding?.resolve(Directionality.of(context)).top ??
        (look.shape.compact ? context.spacing.space1 : null);
    // Beside a text of many lines, what helps with it stays at its start.
    // A finger needs more room than one line of text, so the text stands in the
    // middle of that.
    final least = usesTouch && look.trailing.isNotEmpty ? controlHeight : 0.0;
    Widget atFirstLine(Widget part) => FirstLine(
      text: look.shape.text,
      inset: inset,
      least: least,
      child: part,
    );
    // A field that must be higher than its text keeps it in the middle.
    final content = Align(
      heightFactor: 1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (look.leading case final leading?)
            atFirstLine(
              Padding(padding: const EdgeInsets.only(left: 11), child: leading),
            ),
          Expanded(
            child: FirstLine.field(
              text: look.shape.text,
              inset: inset,
              least: least,
              child: child,
            ),
          ),
          for (final trailing in look.trailing)
            atFirstLine(
              Padding(
                padding: EdgeInsets.only(right: context.spacing.space1),
                child: trailing,
              ),
            ),
        ],
      ),
    );
    final body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      // The icons and the edge belong to the field, so they open it too.
      onTap: enabled ? onEnter : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: switch (shape) {
            // The surface it stands in gives the room around it.
            FieldShape(bare: true) => 0,
            FieldShape(compact: true) => 28,
            _ => controlHeight,
          },
        ),
        child: IconTheme.merge(
          data: IconThemeData(size: 18, color: iconColor),
          child: content,
        ),
      ),
    );
    Widget telling(Widget field) => switch (look.card) {
      null => field,
      final card => FieldCard(
        card: card,
        reached: standing || typing,
        child: field,
      ),
    };
    if (shape.bare) {
      return telling(
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: context.shapes.mediumBorderRadius,
            border: Border.all(
              width: 2,
              color: colors.focusRing.withValues(
                alpha: standing && !context.isMobile ? 1 : 0,
              ),
            ),
          ),
          child: body,
        ),
      );
    }
    // A small window is used by touch, where nothing shows a keyboard.
    final keyboard = !context.isMobile;
    return telling(
      Well(
        open: typing,
        enabled: enabled,
        reacts: !readOnly,
        mark: wrong
            ? colors.danger
            : look.warning != null
            ? colors.warning
            : look.mark,
        ring: keyboard && (standing || typing) ? colors.focusRing : null,
        fill: shape.fill,
        side: shape.side,
        borderRadius:
            shape.radius ??
            const BorderRadius.all(Radius.circular(Well.radius)),
        cursor: enabled && !readOnly
            ? SystemMouseCursors.text
            : SystemMouseCursors.basic,
        child: body,
      ),
    );
  }
}

/// Starts editing from around the field.
///
/// It is off while the field itself is edited, so Enter still reaches the text.
/// Goes into the field that has the keyboard, ready to type. Only a field
/// answers it, so it never presses a button.
class BeginTypingIntent extends Intent {
  const BeginTypingIntent();
}

/// Undoes the last change of whatever surrounds a field, which a field asks for
/// that holds nothing typed to undo.
class UndoLastChangeIntent extends Intent {
  const UndoLastChangeIntent();
}

/// Tells what surrounds a field whether it now [waits] for its first letter,
/// see [InputFieldController.awaitsFirstLetter].
class AwaitsFirstLetter extends Notification {
  const AwaitsFirstLetter(this.waits);

  final bool waits;
}

class _BeginInputAction extends Action<ActivateIntent> {
  _BeginInputAction({
    required this.surroundingNode,
    required this.goesIn,
    required this.onBegin,
  });

  final FocusNode surroundingNode;

  /// Whether there is anything to do inside.
  final bool goesIn;
  final VoidCallback onBegin;

  @override
  bool isEnabled(ActivateIntent intent) =>
      goesIn && surroundingNode.hasPrimaryFocus;

  @override
  void invoke(ActivateIntent intent) => onBegin();
}
