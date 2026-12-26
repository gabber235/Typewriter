import "package:typewriter_panel/typewriter_panel.dart";

export "loading_button_controller.dart";
export "loading_button_controller_hook.dart";
export "loading_icon_button.dart";

/// Selects the Material button treatment used by [LoadingButton].
enum LoadingVariant { filled, text, outlined }

/// Runs one asynchronous action at a time and exposes its progress in a
/// Material button.
///
/// The effective [LoadingButtonController] owns execution state. If no
/// controller is supplied, the hook owned by this widget provides it. A bound
/// callback is never started concurrently, and callback exceptions are kept as
/// controller error state before being surfaced to the user. The error is shown
/// in a tooltip and sent to the nearest scaffold messenger when one exists.
///
/// Use [controller] when another widget must trigger the same action or observe
/// its state. The named constructors select filled, text, or outlined Material
/// treatments, with icon variants that add a leading icon without changing the
/// action contract.
class LoadingButton extends HookWidget {
  const LoadingButton({
    required this.child,
    required this.onPressed,
    this.variant = LoadingVariant.filled,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    this.loading = false,
    super.key,
  }) : icon = null;

  const LoadingButton.icon({
    required this.icon,
    required Widget label,
    required this.onPressed,
    this.variant = LoadingVariant.filled,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : child = label,
       loading = false;

  const LoadingButton.filled({
    required this.child,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.filled,
       icon = null,
       loading = false;

  const LoadingButton.filledIcon({
    required this.icon,
    required Widget label,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.filled,
       child = label,
       loading = false;

  const LoadingButton.text({
    required this.child,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.text,
       icon = null,
       loading = false;

  const LoadingButton.textIcon({
    required this.icon,
    required Widget label,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.text,
       child = label,
       loading = false;

  const LoadingButton.outlined({
    required this.child,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.outlined,
       icon = null,
       loading = false;

  const LoadingButton.outlinedIcon({
    required this.icon,
    required Widget label,
    required this.onPressed,
    this.style,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.controller,
    super.key,
  }) : variant = LoadingVariant.outlined,
       child = label,
       loading = false;

  final LoadingVariant variant;

  final Widget? icon;
  final Widget child;

  final FutureOr<void> Function()? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool>? onFocusChange;
  final FocusNode? focusNode;
  final bool autofocus;
  final Clip clipBehavior;
  final ButtonStyle? style;
  final WidgetStatesController? statesController;
  final LoadingButtonController? controller;

  /// Shows progress and rejects presses while work the action started goes on
  /// after its future completed.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final defaultController = useLoadingButtonController();
    final effectiveController = controller ?? defaultController;

    useListenable(effectiveController);

    useEffect(() {
      effectiveController.bind(
        onPressed: loading ? null : onPressed,
        onError: (error) {
          if (!context.mounted) return;

          final hasScaffold = ScaffoldMessenger.maybeOf(context) != null;
          if (hasScaffold) showErrorSnackBar(context, error);
        },
      );
      return null;
    }, [effectiveController, onPressed, loading]);
    final showsProgress = loading || effectiveController.isLoading;

    final animation = useForwardAnimation(
      play: effectiveController.lastError != null,
    );

    final themeStyle = switch (variant) {
      LoadingVariant.filled => FilledButtonTheme.of(context).style?.copyWith(
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(
              color:
                  style?.foregroundColor?.resolve(states) ??
                  FilledButtonTheme.of(context).style?.foregroundColor
                      ?.resolve(states) ??
                  Theme.of(context).colorScheme.primary,
              width: 3,
            );
          }
          return BorderSide.none;
        }),
      ),
      LoadingVariant.text => TextButtonTheme.of(context).style,
      LoadingVariant.outlined =>
        OutlinedButtonTheme.of(context).style?.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            final baseColor =
                style?.foregroundColor?.resolve(states) ??
                OutlinedButtonTheme.of(context).style?.foregroundColor
                    ?.resolve(states) ??
                Theme.of(context).colorScheme.primary;
            if (states.contains(WidgetState.focused)) {
              return baseColor.withValues(alpha: 0.2);
            }
            if (states.contains(WidgetState.hovered)) {
              return baseColor.withValues(alpha: 0.12);
            }
            return baseColor.withValues(alpha: 0.08);
          }),
        ),
    };
    final mergedStyle = style?.merge(themeStyle) ?? themeStyle;

    final button = switch ((variant, icon)) {
      (LoadingVariant.filled, null) => FilledButton(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : child,
        ),
      ),
      (LoadingVariant.filled, _) => FilledButton.icon(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : icon!,
        ),
        label: child,
      ),
      (LoadingVariant.text, null) => TextButton(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : child,
        ),
      ),
      (LoadingVariant.text, _) => TextButton.icon(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : icon!,
        ),
        label: child,
      ),
      (LoadingVariant.outlined, null) => OutlinedButton(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : child,
        ),
      ),
      (LoadingVariant.outlined, _) => OutlinedButton.icon(
        style: mergedStyle,
        onPressed: effectiveController.canTrigger
            ? effectiveController.handlePress
            : null,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: ElasticSwitcher(
          child: showsProgress ? _Spinner(buttonStyle: mergedStyle) : icon!,
        ),
        label: child,
      ),
    };

    final animated = button
        .animate(controller: animation, autoPlay: false)
        .shakeX();

    if (effectiveController.lastError == null) return animated;

    return Tooltip(message: effectiveController.lastError, child: animated);
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.buttonStyle});

  final ButtonStyle? buttonStyle;

  @override
  Widget build(BuildContext context) {
    final color =
        buttonStyle?.foregroundColor?.resolve({WidgetState.disabled}) ??
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);

    final indicator = CircularProgressIndicator(
      semanticsLabel: "Loading",
      strokeWidth: 3,
      valueColor: AlwaysStoppedAnimation(color),
    );

    // The button around the spinner publishes its icon size here.
    return SizedBox.square(
      dimension: IconTheme.of(context).size,
      child: indicator,
    );
  }
}
