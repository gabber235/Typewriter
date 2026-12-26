import "package:typewriter_panel/typewriter_panel.dart";

/// Asks a question with the command palette and returns the answer, or null
/// when the person or [cancelled] ended it.
///
/// Inside an open palette the question becomes its next step, and the palette
/// goes back to the search before it afterwards. Anywhere else the palette
/// opens above the page. [surface] styles only that window.
Future<T?> showPalette<T>(
  BuildContext context,
  PaletteRequest<T> request, {
  SearchSurfaceStyle surface = const SearchSurfaceStyle(),
  Future<void>? cancelled,
}) {
  if (PaletteScope.maybeRead(context) case final session?) {
    return session.push(request, cancelled: cancelled);
  }
  final navigator = Navigator.of(context);
  late final PopupRoute<T> route;
  route = _PaletteRoute<T>(
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierColor:
        DialogTheme.of(context).barrierColor ??
        Theme.of(context).dialogTheme.barrierColor ??
        context.colors.scrim,
    child: UncontrolledProviderScope(
      container: ProviderScope.containerOf(context),
      child: SelectionOperationsRoot(
        source: SelectionOperationsRoot.of(context),
        child: GlobalModeShortcut(
          child: GlobalOperationShortcuts(
            child: _PaletteDialog<T>(
              request: request,
              surface: surface,
              cancelled: cancelled,
              onDone: (value) {
                if (route.isCurrent) {
                  navigator.pop(value);
                } else if (route.isActive) {
                  navigator.removeRoute(route, value);
                }
              },
            ),
          ),
        ),
      ),
    ),
  );
  return navigator.push(route);
}

/// Where the window starts, as a part of the height of the page.
const _fromTop = 0.08;

final _eased = CurveTween(curve: PaletteFold.curve);
final _drop = Tween(begin: const Offset(0, -0.02), end: Offset.zero);

/// Holds the palette near the top of the window, where its query stays while
/// the results under it change.
class _PaletteDialog<T> extends ConsumerStatefulWidget {
  const _PaletteDialog({
    required this.request,
    required this.surface,
    required this.cancelled,
    required this.onDone,
  });

  final PaletteRequest<T> request;
  final SearchSurfaceStyle surface;
  final Future<void>? cancelled;
  final ValueChanged<T?> onDone;

  @override
  ConsumerState<_PaletteDialog<T>> createState() => _PaletteDialogState<T>();
}

class _PaletteDialogState<T> extends ConsumerState<_PaletteDialog<T>> {
  final _inside = GlobalKey();
  late final _session = PaletteSession(
    parent: ProviderScope.containerOf(context, listen: false),
    prompts: PalettePromptHost(() => _inside.currentContext ?? context),
    onClosed: () {},
  );

  @override
  void initState() {
    super.initState();
    unawaited(
      _session.push(widget.request, cancelled: widget.cancelled).then((value) {
        if (mounted) widget.onDone(value);
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _session.focusQuery();
    });
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opening = ModalRoute.of(context)!.animation!.drive(_eased);
    return PopupFocusHold(
      child: PaletteScope(
        session: _session,
        child: PaletteKeys(
          session: _session,
          child: Column(
            children: [
              Expanded(
                child: SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: FadeTransition(
                      opacity: opening,
                      child: SlideTransition(
                        position: opening.drive(_drop),
                        child: Padding(
                          padding: EdgeInsets.all(context.spacing.space4)
                              .copyWith(
                                top: max(
                                  context.spacing.space4,
                                  MediaQuery.sizeOf(context).height * _fromTop,
                                ),
                              ),
                          child: PaletteTraversal(child: _window(context)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // It covers the shortcuts of the page and stays there while the
              // results above it change.
              FadeTransition(
                opacity: opening,
                child: TextFieldTapRegion(
                  child: ColoredBox(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    // Its buttons repeat the keys of what has the focus, and
                    // would leave when the focus moved to them.
                    child: const ExcludeFocus(
                      child: SafeArea(top: false, child: ActionRow()),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _window(BuildContext context) {
    final surface = widget.surface;
    final fill = surface.fill ?? context.colors.surfaceContainer;
    final shape = surface.shape ?? context.shapes.mediumShape;
    final size = MediaQuery.sizeOf(context);
    return ConstrainedBox(
      constraints: surface.constraints ?? const BoxConstraints(maxWidth: 880),
      child: Material(
        key: _inside,
        color: fill,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Surface(
          color: fill,
          foreground: context.colors.contentPrimary,
          secondaryForeground: context.colors.contentSecondary,
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 165),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: surface.padding ?? EdgeInsets.zero,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.all(context.spacing.space2),
                    child: PaletteQueryBox(
                      session: _session,
                      fill: widget.request.fieldStyle.decoration?.fillColor,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: PaletteQueryBar(session: _session),
                      ),
                    ),
                  ),
                  Flexible(
                    child: PaletteContent(
                      session: _session,
                      windowHeight: size.height,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaletteRoute<T> extends PopupRoute<T> {
  _PaletteRoute({
    required this.child,
    required this.themes,
    required this.barrierColor,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final Widget child;
  final CapturedThemes themes;

  @override
  final Color barrierColor;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(child);
}
