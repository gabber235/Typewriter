import "package:typewriter_panel/typewriter_panel.dart";

/// Decides whether a key event should be consumed before it reaches the input.
typedef KeyEventBlocker = bool Function(BuildContext context, KeyEvent event);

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

  VoidCallback? _endInteraction;
  VoidCallback? _beginInteraction;

  final bool _ownsInputFocusNode;
  final bool _ownsSurroundingFocusNode;

  void requestInputFocus() => inputFocusNode.requestFocus();

  void requestSurroundingFocus() => surroundingFocusNode.requestFocus();

  void beginInteraction() => _beginInteraction?.call();

  void endInteraction() => _endInteraction?.call();

  void dispose() {
    if (_ownsInputFocusNode) inputFocusNode.dispose();
    if (_ownsSurroundingFocusNode) surroundingFocusNode.dispose();
  }
}

/// Container that unifies focus highlighting, surrounding focus behavior,
/// and action shortcuts for inputs with separate editing and navigation focus.
/// Supply the inner input via [child] and its [controller].
class InputFieldContainer extends HookConsumerWidget {
  const InputFieldContainer({
    required this.controller,
    required this.child,
    this.actions,
    this.inputActions,
    this.surroundingActions,
    this.borderRadius,
    this.onInputFocus,
    this.onDismiss,
    this.autofocus = false,
    super.key,
  });

  /// Coordinates the focus nodes; its creator retains disposal responsibility.
  final InputFieldController controller;

  /// The actual input widget to render (e.g. TextField, DropdownMenu).
  final Widget child;

  /// Actions available whenever either surrounding or input has focus.
  final List<ActionShortcut>? actions;

  /// Actions available when the inner input has primary focus.
  final List<ActionShortcut>? inputActions;

  /// Actions available when the surrounding container has primary focus.
  final List<ActionShortcut>? surroundingActions;

  /// Optional border radius for the highlight.
  final BorderRadius? borderRadius;

  /// Called when the input is focused.
  final VoidCallback? onInputFocus;

  /// Called when a dismiss intent is handled while the input is focused.
  /// Dismissing leaves the field but keeps what was typed.
  final VoidCallback? onDismiss;

  /// Whether the surrounding focus should request focus automatically.
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inputFocusNode = controller.inputFocusNode;
    final surroundingNode = controller.surroundingFocusNode;

    useListenable(surroundingNode);
    useListenable(inputFocusNode);

    final focusType = useState(FocusType.none);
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
    }, [controller, id, modeCoordinator, onInputFocus]);

    return FocusHighlight(
      type: focusType.value,
      borderRadius: borderRadius ?? context.shapes.largeBorderRadius,
      child: Actions(
        actions: {
          ActivateIntent: _BeginInputAction(
            surroundingNode: surroundingNode,
            onBegin: () => modeCoordinator.begin(id),
          ),
        },
        child: ManagedActionSet(
          shortcuts: [
            if (surroundingNode.hasPrimaryFocus) ...[
              ActionShortcut(
                command: ItemCommands.activate,
                label: "Focus Input",
                priority: 100,
              ),
              ...?surroundingActions,
              ...?actions,
            ],
          ],
          child: Focus(
            focusNode: surroundingNode,
            autofocus: autofocus,
            debugLabel: "SurroundingInputFieldContainer",
            descendantsAreTraversable: false,
            includeSemantics: false,
            onFocusChange: (_) {
              focusType.value = FocusHighlighting.onlyPrimary(surroundingNode);
            },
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
                  if (inputFocusNode.hasPrimaryFocus) ...{
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (intent) {
                        onDismiss?.call();
                        modeCoordinator.end(id);
                        return null;
                      },
                    ),
                  },
                },
                child: ManagedActionSet(
                  shortcuts: [
                    if (inputFocusNode.hasPrimaryFocus) ...[
                      ...?inputActions,
                      ...?actions,
                    ],
                  ],
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Starts editing from around the field.
///
/// It is off while the field itself is edited, so Enter still reaches the text.
class _BeginInputAction extends Action<ActivateIntent> {
  _BeginInputAction({required this.surroundingNode, required this.onBegin});

  final FocusNode surroundingNode;
  final VoidCallback onBegin;

  @override
  bool isEnabled(ActivateIntent intent) => surroundingNode.hasPrimaryFocus;

  @override
  void invoke(ActivateIntent intent) => onBegin();
}
