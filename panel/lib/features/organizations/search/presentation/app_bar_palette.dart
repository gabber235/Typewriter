import "package:typewriter_panel/typewriter_panel.dart";

/// The space the app bar leaves above itself and beside it.
const _margin = 2.0;

/// The width of the focus ring around the closed bar.
const _ring = 2.0;

/// The app bar is gone after the first half of the opening.
final _barFade = Tween<double>(
  begin: 1,
  end: 0,
).chain(CurveTween(curve: const Interval(0, 0.5)));

/// Arranges the workspace [child] below an app bar that primary search grows
/// out of.
///
/// The search button in the bar and its shortcut open the same palette, and so
/// does everything that asks what to create, see [CreationAsked]. While
/// it is open the workspace stands lower and the palette has the keyboard. A
/// [PaletteActionRow] in the workspace stays where it is.
class AppBarPalette extends ConsumerStatefulWidget {
  const AppBarPalette({
    required this.navigation,
    required this.actions,
    required this.child,
    this.leading,
    super.key,
  });

  /// Stands before the [navigation], such as the menu of a phone.
  final Widget? leading;
  final Widget navigation;
  final List<AppBarItem> actions;
  final Widget child;

  @override
  ConsumerState<AppBarPalette> createState() => _AppBarPaletteState();
}

class _AppBarPaletteState extends ConsumerState<AppBarPalette>
    with TickerProviderStateMixin {
  static const _height = 48.0;
  late final _fold = PaletteFold(this);
  final _strip = GlobalKey();
  final _trigger = GlobalKey();
  final _content = GlobalKey();

  /// The palette on screen, also while it closes.
  PaletteSession? _session;

  ProviderSubscription<AsyncValue<AuthoringDocument>>? _names;

  /// Whether the results are built. They come a frame after the query, so the
  /// bar answers at once.
  var _unfolded = false;
  bool get _open => _session?.isOpen ?? false;

  /// The pointer that pressed the action row, which does not close the palette
  /// as the rest of the workspace does.
  int? _actionRowPointer;

  /// Where the search button rests, which the query grows from.
  var _origin = Rect.zero;
  FocusNode? _returnFocus;

  @override
  void initState() {
    super.initState();
    _fold.opening.addStatusListener((status) {
      if (status.isDismissed && !_open) _replaceSession(null);
    });
  }

  @override
  void dispose() {
    _names?.close();
    _fold.dispose();
    _session?.dispose();
    super.dispose();
  }

  /// Keeps the filters of [session] on the places they name. A person who just
  /// typed a name can press the button for a new page before that name counts.
  void _followNames(PaletteSession session) {
    var before = ref.read(selectedWorkingAuthoringDocumentProvider).value;
    _names?.close();
    _names = ref.listenManual(selectedWorkingAuthoringDocumentProvider, (
      _,
      next,
    ) {
      final now = next.value;
      if (now == null || identical(now, before)) return;
      final last = before;
      before = now;
      if (last == null || !session.isOpen) return;
      session.changeFilters((filter) => now.renamedSince(last, filter));
    });
  }

  void _replaceSession(PaletteSession? next) {
    final previous = _session;
    setState(() {
      _session = next;
      _resultsBuilt = null;
      _queryBuilt = null;
    });
    // Its widgets leave with the next frame.
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  /// Opens on everything, or on what can be created for [asked].
  void _search([AskedCreation? asked]) {
    if (_open) {
      if (asked == null) return _session!.focusQuery();
      _session!.close();
    }
    _returnFocus ??= FocusManager.instance.primaryFocus;
    _measureOrigin();
    final session = PaletteSession(
      parent: ProviderScope.containerOf(context, listen: false),
      prompts: PalettePromptHost(() => _content.currentContext ?? context),
      onClosed: _closed,
    );
    unawaited(
      session
          .push(ref.read(primarySearchRequestProvider(aim: asked?.aim)))
          .whenComplete(() => asked?.answered()),
    );
    _followNames(session);
    _replaceSession(session);
    _unfolded = false;
    _move();
    _afterFrame(() {
      if (!_open) return;
      _session!.focusQuery();
      setState(() => _unfolded = true);
    });
  }

  void _closed() {
    _names?.close();
    _names = null;
    _measureOrigin();
    setState(() {});
    _afterFrame(() {
      if (_open) return;
      final previous = _returnFocus;
      _returnFocus = null;
      if (previous != null &&
          (previous.context?.mounted ?? false) &&
          previous.canRequestFocus) {
        previous.requestFocus();
      } else {
        FocusManager.instance.primaryFocus?.unfocus();
      }
    });
    _move();
  }

  void _move() => _fold.move(
    open: _open,
    animate: !MediaQuery.disableAnimationsOf(context),
  );

  void _afterFrame(VoidCallback act) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) act();
      });

  void _measureOrigin() {
    final strip = _strip.currentContext?.findRenderObject() as RenderBox?;
    final trigger = _trigger.currentContext?.findRenderObject() as RenderBox?;
    if (strip == null || trigger == null) return;
    _origin =
        trigger.localToGlobal(Offset.zero, ancestor: strip) & trigger.size;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(creationAskedProvider, (_, asked) {
      if (asked != null) _search(asked);
    });
    final ring = context.isMobile ? 0.0 : _ring;
    // In a title bar it stands in line with the buttons of the window.
    final margin = ref.watch(windowBarProvider) == null
        ? _margin
        : (WindowBar.height - _height) / 2 - ring;
    final rest =
        MediaQuery.paddingOf(context).top + margin + 2 * ring + _height;
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: GeneralCommands.search,
          priority: -12,
          icon: const Icon(Icons.search_rounded),
          onInvoke: (_) => _search(),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, shell) => Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _bar(context, shell.biggest, margin),
            ),
            // The workspace keeps its place and size in the layout and is
            // only painted lower, so nothing in it changes while the palette
            // moves.
            Positioned.fill(
              top: rest,
              child: ClipRect(
                child: PaletteShift(
                  fold: _fold,
                  child: _SteadyScope(
                    fold: _fold,
                    onPointerDown: (event) => _actionRowPointer = event.pointer,
                    child: Listener(
                      onPointerDown: (event) {
                        if (_open && event.pointer != _actionRowPointer) {
                          _session!.close();
                        }
                      },
                      child: ExcludeFocus(
                        excluding: _open,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, Size shell, double margin) {
    final rest = context.colors.ground;
    final open = context.colors.surfaceContainer;
    final radius = context.shapes.mediumBorderRadius;
    final session = _session;
    // A click on the bar's own controls leaves the focus in its field.
    return TextFieldTapRegion(
      child: Pane(
        id: "appbar",
        // The ring below follows the bar, not the folded results under it.
        highlightOnFocus: false,
        margin: EdgeInsets.fromLTRB(_margin, margin, _margin, 0),
        borderRadius: null,
        child: _BarRing(
          // While open, the ring around the query takes its place.
          shown: session == null,
          borderRadius: radius,
          child: SafeArea(
            bottom: false,
            child: CustomPaint(
              painter: PaletteBackdrop(
                fold: _fold,
                strip: _height,
                closed: rest,
                open: open,
                radius: radius,
              ),
              child: PaletteTraversal(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NoticesBelow(
                      child: SizedBox(
                        height: _height,
                        child: _BarSurface(
                          color: rest,
                          child: _stripOf(context),
                        ),
                      ),
                    ),
                    if (session != null && _unfolded)
                      PaletteReveal(
                        key: ObjectKey(session),
                        fold: _fold,
                        onHeight: (height) => _fold.fit(
                          height,
                          animate: !MediaQuery.disableAnimationsOf(context),
                        ),
                        child: _inert(
                          when: !_open,
                          child: _results(session, shell),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The results and the query keep the widget they have for as long as nothing
  /// about it changes, so opening and closing do not build them again.
  ((PaletteSession, Size), Widget)? _resultsBuilt;
  ((PaletteSession, double), Widget)? _queryBuilt;

  Widget _results(PaletteSession session, Size shell) {
    final about = (session, shell);
    if (_resultsBuilt case (final last, final built) when last == about) {
      return built;
    }
    final results = Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: shell),
        child: _BarSurface(
          color: context.colors.surfaceContainer,
          child: PaletteScope(
            session: session,
            child: PaletteKeys(
              key: _content,
              session: session,
              child: PaletteContent(
                session: session,
                windowHeight: shell.height,
              ),
            ),
          ),
        ),
      ),
    );
    _resultsBuilt = (about, results);
    return results;
  }

  Widget _queryOf(PaletteSession session, double width) {
    final about = (session, width);
    if (_queryBuilt case (final last, final built) when last == about) {
      return built;
    }
    final query = PaletteKeys(
      session: session,
      child: PaletteQueryBox(
        session: session,
        // At its full width, cut off while the box still grows.
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: width,
          maxWidth: width,
          child: PaletteQueryBar(session: session),
        ),
      ),
    );
    _queryBuilt = (about, query);
    return query;
  }

  Widget _inert({required bool when, required Widget child}) => ExcludeFocus(
    excluding: when,
    child: ExcludeSemantics(
      excluding: when,
      child: IgnorePointer(ignoring: when, child: child),
    ),
  );

  Widget _stripOf(BuildContext context) => LayoutBuilder(
    key: _strip,
    builder: (context, constraints) {
      final controls = ref.watch(windowBarProvider);
      final left = controls?.leftRoom ?? 0;
      final right = controls?.rightRoom ?? 0;
      final full = Rect.fromLTRB(
        left + 8,
        (constraints.maxHeight - 40) / 2,
        constraints.maxWidth - right - 8,
        (constraints.maxHeight + 40) / 2,
      );
      final session = _session;
      return Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: _fold.opening.drive(_barFade),
              child: _inert(
                when: _open,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: left + context.spacing.space2,
                    right: right + context.spacing.space2,
                  ),
                  child: Row(
                    spacing: context.spacing.space1,
                    children: [
                      // Beside the rest, so it takes no room from the places.
                      ?widget.leading,
                      Expanded(
                        child: CustomAppBarLayout(
                          spacing: context.spacing.space2,
                          navigation: widget.navigation,
                          primary: AppBarItem.adaptive(
                            key: const ValueKey("search"),
                            collapseOrder: 0,
                            child: KeyedSubtree(
                              key: _trigger,
                              child: PrimarySearchButton(onPressed: _search),
                            ),
                          ),
                          actions: widget.actions,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (session != null)
            AnimatedBuilder(
              key: ObjectKey(session),
              animation: _fold.opening,
              builder: (context, box) => Positioned.fromRect(
                rect: Rect.lerp(_origin, full, _fold.opening.value)!,
                child: box!,
              ),
              child: _inert(when: !_open, child: _queryOf(session, full.width)),
            ),
        ],
      );
    },
  );
}

/// Tells what stands on the bar which color it stands on.
class _BarSurface extends StatelessWidget {
  const _BarSurface({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Surface(
      color: color,
      foreground: context.colors.contentPrimary,
      secondaryForeground: context.colors.contentSecondary,
      child: child,
    ),
  );
}

/// Lets an action row keep its place while the workspace around it moves.
class _SteadyScope extends InheritedWidget {
  const _SteadyScope({
    required this.fold,
    required this.onPointerDown,
    required super.child,
  });

  final PaletteFold fold;

  /// Hears a pointer on the action row before the workspace around it does.
  final PointerDownEventListener onPointerDown;

  static _SteadyScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SteadyScope>()!;

  @override
  bool updateShouldNotify(_SteadyScope oldWidget) =>
      !identical(fold, oldWidget.fold);
}

/// The shortcut row of the workspace, which stays at the bottom of the window
/// while the palette moves the workspace around it.
class PaletteActionRow extends StatelessWidget {
  const PaletteActionRow({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = _SteadyScope.of(context);
    return PaletteShift(
      fold: scope.fold,
      back: true,
      child: Listener(
        onPointerDown: scope.onPointerDown,
        // Its buttons act on the query, so a click leaves the focus there.
        child: TextFieldTapRegion(
          child: ColoredBox(
            color: context.colors.ground,
            child: const ActionRow(),
          ),
        ),
      ),
    );
  }
}

/// The focus ring of the closed bar. It follows the focus on its own, so the
/// bar does not build again when the focus enters it.
class _BarRing extends HookWidget {
  const _BarRing({
    required this.shown,
    required this.borderRadius,
    required this.child,
  });

  final bool shown;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final node = useFocusNode(
      debugLabel: "App bar",
      canRequestFocus: false,
      skipTraversal: true,
    );
    final type = useListenableSelector(
      FocusManager.instance,
      () => FocusHighlighting.primaryAndChild(node),
    );
    return Focus(
      focusNode: node,
      child: FocusHighlight(
        type: shown ? type : FocusType.none,
        borderRadius: borderRadius,
        size: _ring,
        child: child,
      ),
    );
  }
}
