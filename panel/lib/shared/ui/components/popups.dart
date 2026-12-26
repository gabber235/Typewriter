import "package:typewriter_panel/typewriter_panel.dart";

/// Presents an asynchronous confirmation action inside an [AlertDialog].
///
/// The dialog owns the countdown and transient loading state. [onConfirm] is
/// awaited before the confirm action returns `true`. The cancel action returns
/// `false` and invokes [onCancel]; route dismissal can return no result without
/// invoking that callback. Supply [body] or [content], with [body] taking
/// precedence. Use [showConfirmationDialogue] for the normal route
/// integration, including the panel's keyboard and provider context.
class ConfirmationDialogue extends HookWidget {
  const ConfirmationDialogue({
    required this.title,
    required this.confirmText,
    required this.confirmIcon,
    required this.confirmColor,
    required this.onConfirmColor,
    required this.delayConfirm,
    required this.cancelText,
    required this.cancelIcon,
    required this.onConfirm,
    this.titleColor,
    this.body,
    this.content,
    this.onCancel,
    super.key,
  }) : assert(
         content != null || body != null,
         "Either content or body must be provided",
       );

  /// The title of the dialogue.
  final String title;

  /// The color for the title text.
  final Color? titleColor;

  /// Rich content explaining the action being confirmed.
  ///
  /// Takes precedence over [content] when both are supplied.
  final Widget? body;

  /// Plain text explaining the action being confirmed.
  ///
  /// Used when [body] is absent.
  final String? content;

  /// Label for the action that commits the confirmation.
  final String confirmText;

  /// Icon identifier displayed beside [confirmText].
  final String confirmIcon;

  /// Background color for the confirm action.
  final Color confirmColor;

  /// Foreground color for the confirm action.
  final Color onConfirmColor;

  /// Counts down this duration's whole seconds before enabling confirmation.
  ///
  /// The countdown is displayed in the confirm label. This is useful before
  /// an irreversible action.
  final Duration delayConfirm;

  /// The text of the cancel button
  final String cancelText;

  /// An icon to display on the cancel button
  final String cancelIcon;

  /// The asynchronous operation to run after confirmation.
  ///
  /// The confirm action dismisses the route after successful completion if it
  /// is still mounted. Other dismissal actions remain available while waiting.
  final FutureOr<void> Function()? onConfirm;

  /// Optional notification that the user cancelled the dialog.
  final Function? onCancel;

  @override
  Widget build(BuildContext context) {
    final secondsLeft = useState(delayConfirm.inSeconds);
    final canConfirm = secondsLeft.value <= 0;
    final confirmController = useLoadingButtonController();
    useListenable(confirmController);

    useTimer(1.seconds, (timer) {
      secondsLeft.value--;
      if (secondsLeft.value <= 0) {
        timer.cancel();
      }
    });

    void cancel() {
      Navigator.of(context).pop(false);
      onCancel?.call();
    }

    Future<void> confirm() async {
      await onConfirm?.call();
      if (!context.mounted) return;
      Navigator.of(context).pop(true);
    }

    return ManagedActionSet(
      shortcuts: [
        if (canConfirm && !confirmController.isLoading)
          ActionShortcut(
            command: ItemCommands.mainAction,
            label: confirmText,
            priority: 100,
            onInvoke: (_) {
              confirmController.trigger();
            },
          ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: cancelText,
          priority: 99,
          onInvoke: (_) => cancel(),
          show: false,
        ),
      ],
      child: AlertDialog(
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge!
              .copyWith(color: titleColor),
        ),
        content: body ?? Text(content!),
        actions: [
          TextButton.icon(
            autofocus: !canConfirm,
            icon: Icones(
              cancelIcon,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
            label: Text(cancelText),
            onPressed: cancel,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          LoadingButton.filledIcon(
            controller: confirmController,
            autofocus: canConfirm,
            style: FilledButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: onConfirmColor,
            ),
            icon: Icones(confirmIcon, size: 16),
            label: Text(
              canConfirm ? confirmText : "$confirmText (${secondsLeft.value})",
            ),
            onPressed: canConfirm ? confirm : null,
          ),
        ],
      ),
    );
  }
}

/// Shows a confirmation dialog and returns whether confirmation completed.
///
/// The caller's [onConfirm] is awaited. Holding either Shift key bypasses the
/// dialog when [delayConfirm] has zero whole seconds. For a longer delay, Shift
/// still shows the dialog but removes its countdown. A dismissed dialog
/// returns `false`.
Future<bool> showConfirmationDialogue({
  required BuildContext context,
  String title = "Are you sure?",
  Color? titleColor,
  String? content = "This action cannot be undone.",
  Widget? body,
  String confirmText = "Confirm",
  String confirmIcon = Fa6Solid.trash,
  Color? confirmColor,
  Color? onConfirmColor,
  Duration delayConfirm = Duration.zero,
  String cancelText = "Cancel",
  String cancelIcon = Fa6Solid.xmark,
  FutureOr<void> Function()? onConfirm,
  Function? onCancel,
}) async {
  // Shift bypasses a zero second dialog and removes longer countdowns below.
  final hasShiftDown = HeldCommands.skipQuestion.isHeld;
  if (hasShiftDown && delayConfirm.inSeconds == 0) {
    await onConfirm?.call();
    return true;
  }

  return await showAdvancedDialog<bool>(
        context: context,
        builder: (context) => ConfirmationDialogue(
          title: title,
          titleColor: titleColor,
          content: body != null ? null : content,
          body: body,
          confirmText: confirmText,
          confirmIcon: confirmIcon,
          confirmColor: confirmColor ?? Theme.of(context).colorScheme.error,
          onConfirmColor:
              onConfirmColor ?? Theme.of(context).colorScheme.onError,
          delayConfirm: hasShiftDown ? Duration.zero : delayConfirm,
          cancelText: cancelText,
          cancelIcon: cancelIcon,
          onConfirm: onConfirm,
          onCancel: onCancel,
        ),
      ) ??
      false;
}

/// Shows a dialog with Typewriter's provider, responsive, and keyboard context.
///
/// Unlike calling [showDialog] directly, the builder can access the existing
/// Riverpod container and the panel's global shortcuts. The returned future
/// carries the route result, or null when no result was supplied.
///
/// The dialog covers the whole panel but stays inside it, also when the panel
/// itself is shown inside another app, such as Widgetbook.
Future<T?> showAdvancedDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) {
  // Read once: the dialog outlives [context] while it closes, such as when
  // the dialog's action removed the resource it was opened from.
  final container = ProviderScope.containerOf(context);
  final navigator = _panelNavigatorOf(context);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return showDialog<T>(
    context: navigator.context,
    builder: (ctx) => UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, child) {
          return Shortcuts(
            shortcuts: flutterShortcuts(ref.watch(keyBindingsProvider)),
            child: GlobalModeShortcut(
              child: ManagedActionSet(
                shortcuts: ref.watch(dialogShortcutsProvider),
                child: Responsive(
                  child: themes.wrap(Builder(builder: builder)),
                ),
              ),
            ),
          );
        },
      ),
    ),
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: false,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    traversalEdgeBehavior: traversalEdgeBehavior,
    fullscreenDialog: fullscreenDialog,
    requestFocus: requestFocus,
    animationStyle: animationStyle,
  );
}

/// The outermost navigator of the panel around [context].
///
/// Everything of the panel is below its provider scope, so a navigator without
/// one belongs to an app around the panel.
NavigatorState _panelNavigatorOf(BuildContext context) {
  var navigator = Navigator.of(context);
  while (true) {
    final outer = navigator.context.findAncestorStateOfType<NavigatorState>();
    final scope = outer?.context
        .findAncestorWidgetOfExactType<UncontrolledProviderScope>();
    if (outer == null || scope == null) return navigator;
    navigator = outer;
  }
}
