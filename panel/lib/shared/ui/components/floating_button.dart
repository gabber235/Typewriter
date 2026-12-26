import "package:typewriter_panel/typewriter_panel.dart";

/// Overlays the main action of a page on the lower right of [child], named by
/// [label] beside [icon].
///
/// While [onPressed] runs, the button disables repeated activation and shows a
/// progress indicator. When it throws an exception the button shakes and turns
/// red for a moment, and a snackbar tells what went wrong when a scaffold
/// messenger is available; the caller still owns the underlying operation and
/// its durable state.
class FloatingButton extends HookWidget {
  const FloatingButton({
    required this.child,
    required this.icon,
    required this.label,
    this.onPressed,
    super.key,
  });

  static const _failureShows = Duration(seconds: 2);

  final Widget child;
  final Widget icon;
  final String label;
  final FutureOr<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    final controller = useLoadingButtonController();
    useListenable(controller);
    controller.bind(
      onPressed: onPressed,
      onError: (error) {
        if (!context.mounted) return;
        if (ScaffoldMessenger.maybeOf(context) != null) {
          showErrorSnackBar(context, error);
        }
      },
    );
    final failed = useState(false);
    useEffect(() {
      failed.value = controller.lastError != null;
      if (!failed.value) return null;
      final calm = Timer(_failureShows, () => failed.value = false);
      return calm.cancel;
    }, [controller.lastError]);
    final animation = useForwardAnimation(play: controller.lastError != null);

    final focusNode = useFocusNode();
    final focused = useListenableSelector(
      focusNode,
      () => focusNode.hasPrimaryFocus,
    );
    final byKeyboard =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (controller) {
      _ when failed.value => (colors.error, colors.onError),
      LoadingButtonController(canTrigger: true) => (null, null),
      _ => (Theme.of(context).disabledColor, colors.onSurface),
    };

    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          right: context.spacing.space4,
          bottom: context.spacing.space4,
          child: FloatingActionButton.extended(
            // Pages nest; a shared hero tag would clash between them.
            heroTag: null,
            focusNode: focusNode,
            onPressed: controller.canTrigger ? controller.handlePress : null,
            backgroundColor: background,
            foregroundColor: foreground,
            shape: RoundedRectangleBorder(
              borderRadius: context.shapes.largeBorderRadius,
              side: focused && byKeyboard
                  ? BorderSide(color: context.colors.focusRing, width: 2)
                  : BorderSide.none,
            ),
            icon: ElasticSwitcher(
              child: controller.isLoading
                  ? _Spinner(color: colors.onSurface)
                  : icon,
            ),
            label: Text(label),
          ).animate(controller: animation, autoPlay: false).shakeX(),
        ),
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: IconTheme.of(context).size ?? 24,
    child: CircularProgressIndicator(
      semanticsLabel: "In progress",
      strokeWidth: 3,
      valueColor: AlwaysStoppedAnimation(color),
    ),
  );
}
