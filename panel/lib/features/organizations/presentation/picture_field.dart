import "package:typewriter_panel/typewriter_panel.dart";

/// How round the corners of a logo are, as a part of its side.
const _roundness = 0.24;

/// The logo that [draft] makes, as large as [size]. It follows every change.
class DraftLogo extends StatelessWidget {
  const DraftLogo(this.draft, {required this.size, super.key});

  final PictureDraft draft;
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final own = draft.own;
      return _Turning(
        id: own ?? draft.address,
        child: own == null
            ? OrganizationLogo(
                logoUrl: draft.address,
                size: size,
                borderRadius: size * _roundness,
              )
            : SizedBox.square(
                dimension: size,
                child: _OwnLogo(draft: draft, picture: own),
              ),
      );
    },
  );
}

/// Lets a person give an organization a picture: one of their own, chosen or
/// dropped anywhere on the window, or a drawn one. Their own lies in its square
/// right here, where they move and zoom it.
///
/// Without a place to store pictures, see [ownPictures], it only draws.
class PictureField extends HookConsumerWidget {
  const PictureField(this.draft, {this.onDragged, super.key});

  final PictureDraft draft;

  /// Hears when files come over the window, and when they are gone.
  final ValueChanged<bool>? onDragged;

  /// Where the words no longer fit beside the square.
  static const _narrow = 400.0;
  static const _large = 148.0;
  static const _small = 116.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useListenable(draft);
    final pictures = ref.watch(ownPicturesProvider);
    final dragged = useFileDrop(
      ref,
      pictures == null ? null : (files) => unawaited(draft.take(files.first)),
    );
    useEffect(() {
      // Whoever hears it may not build again during this build.
      if (onDragged case final onDragged?) {
        scheduleMicrotask(() {
          if (context.mounted) onDragged(dragged);
        });
      }
      return null;
    }, [dragged]);

    Future<void> choose() async {
      final file = await pictures!.choose();
      if (file != null) await draft.take(file);
    }

    final spacing = context.spacing;
    return LayoutBuilder(
      builder: (context, place) {
        final narrow = place.maxWidth < _narrow;
        final side = narrow ? _small : _large;
        final square = SizedBox.square(
          dimension: side,
          child: _Square(
            draft: draft,
            dragged: dragged,
            onChoose: pictures == null ? null : choose,
          ),
        );
        final help = _Help(
          draft: draft,
          dragged: dragged,
          possible: pictures != null,
        );
        final zoom = SizedBox(
          height: spacing.space8,
          child: _Swaps(
            id: draft.own != null,
            alignment: Alignment.centerLeft,
            child: draft.own == null
                ? _Title(dragged: dragged, possible: pictures != null)
                : _Zoom(draft),
          ),
        );
        final choosing = pictures == null
            ? null
            : Button(
                label: draft.own == null
                    ? "Choose a picture"
                    : "Choose another",
                busyLabel: "Reading",
                icon: const Icon(Icons.add_photo_alternate_outlined),
                size: ButtonSize.small,
                working: draft.reading,
                onPressed: choose,
              );
        final other = _OtherWay(draft);
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: spacing.space4,
                children: [
                  square,
                  Expanded(
                    child: ConstrainedBox(
                      // As high as the square, or more where buttons are
                      // large enough for a finger.
                      constraints: BoxConstraints(minHeight: side),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          zoom,
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: spacing.space2,
                            children: [?choosing, other],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              help,
            ],
          );
        }
        return Row(
          spacing: spacing.space5,
          children: [
            square,
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  zoom,
                  help,
                  SizedBox(height: spacing.space2),
                  Row(
                    spacing: spacing.space2,
                    children: [
                      if (choosing != null) Flexible(child: choosing),
                      Flexible(child: other),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What the place is for, until there is a picture in it.
class _Title extends StatelessWidget {
  const _Title({required this.dragged, required this.possible});

  final bool dragged;
  final bool possible;

  @override
  Widget build(BuildContext context) => ButtonLabel(
    text: switch ((possible, dragged)) {
      (false, _) => "Drawn for you",
      (_, true) => "Let go to use it",
      _ => "Add your own icon",
    },
    style: Theme.of(context).textTheme.titleMedium!,
    rippling: false,
  );
}

/// How to place their own picture, or what is wrong with their file. It takes
/// no room while there is nothing to tell.
class _Help extends StatelessWidget {
  const _Help({
    required this.draft,
    required this.dragged,
    required this.possible,
  });

  final PictureDraft draft;
  final bool dragged;
  final bool possible;

  @override
  Widget build(BuildContext context) {
    final problem = dragged ? null : draft.problem;
    final text =
        problem ??
        switch ((possible, draft.own != null)) {
          (false, _) =>
            "Your own icon cannot be stored yet. Draw until you like one.",
          (_, true) when context.isMobile => "Drag it, and pinch to zoom.",
          (_, true) =>
            "Drag it, or use the arrow keys. Scroll to zoom, also out.",
          _ => null,
        };
    final style = Theme.of(context).textTheme.bodySmall!;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: EdgeInsets.only(top: context.spacing.space2),
              child: Semantics(
                liveRegion: problem != null,
                child: SizedBox(
                  // Room for two lines, so nothing moves when it says
                  // something else.
                  height: MediaQuery.textScalerOf(context).scale(40),
                  width: double.infinity,
                  child: _Swaps(
                    id: text,
                    alignment: Alignment.topLeft,
                    child: Text(
                      text,
                      style: style.copyWith(
                        color: problem == null
                            ? context.colors.contentSecondary
                            : context.colors.contentDanger,
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// How large their picture is.
class _Zoom extends HookWidget {
  const _Zoom(this.draft);

  final PictureDraft draft;

  @override
  Widget build(BuildContext context) {
    // It still shows for a moment once the picture is removed.
    final last = useRef((size: const Size.square(1), zoom: 1.0));
    if (draft.own case final own?) {
      last.value = (size: own.size, zoom: draft.fit.zoom);
    }
    final (:size, :zoom) = last.value;
    return Row(
      spacing: context.spacing.space3,
      children: [
        ExcludeSemantics(
          child: Text("Zoom", style: Theme.of(context).textTheme.titleMedium),
        ),
        Expanded(
          child: Slider(
            value: zoom,
            range: SliderRange(PictureFit.farthest(size), PictureFit.closest),
            display: (zoom) => "${(zoom * 100).round()}%",
            typedUnit: 0.01,
            semanticLabel: "Zoom",
            onChanged: draft.zoomTo,
          ),
        ),
      ],
    );
  }
}

/// The small way besides their own picture: another drawn one, or back to that.
class _OtherWay extends StatelessWidget {
  const _OtherWay(this.draft);

  final PictureDraft draft;

  @override
  Widget build(BuildContext context) {
    final draws = draft.own == null;
    return Button(
      label: draws ? "Draw another" : "Remove yours",
      icon: _Swaps(
        id: draws,
        alignment: Alignment.center,
        child: Icon(draws ? Icons.casino_outlined : Icons.undo_rounded),
      ),
      strength: ButtonStrength.plain,
      size: ButtonSize.small,
      onPressed: draws ? () => draft.drawAnother(context) : draft.removeOwn,
    );
  }
}

/// The logo itself. It asks for a picture until there is one, and then it is
/// where a person places it.
class _Square extends HookWidget {
  const _Square({
    required this.draft,
    required this.dragged,
    required this.onChoose,
  });

  final PictureDraft draft;
  final bool dragged;

  /// Chooses a file, or null where that is not possible.
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    // The keyboard stays on it when a picture comes or goes.
    final focus = useFocusNode(debugLabel: "Picture");
    final onChoose = this.onChoose;
    return LayoutBuilder(
      builder: (context, place) {
        final side = place.maxWidth;
        final logo = DraftLogo(draft, size: side);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: draft.own != null
                  ? _Stage(draft: draft, focusNode: focus, child: logo)
                  : Pressable(
                      label: onChoose == null
                          ? "Draw another picture"
                          : "Choose a picture",
                      radius: side * _roundness,
                      focusNode: focus,
                      onPressed:
                          onChoose ??
                          () => unawaited(draft.drawAnother(context)),
                      child: logo,
                    ),
            ),
            if (onChoose != null) ...[
              Positioned(
                right: -6,
                bottom: -6,
                child: IgnorePointer(
                  child: _Badge(shown: draft.own == null && !dragged),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: _DropLight(shown: dragged, radius: side * _roundness),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Says that something of theirs goes here.
class _Badge extends HookWidget {
  const _Badge({required this.shown});

  final bool shown;

  @override
  Widget build(BuildContext context) {
    final there = useSpringTo(
      shown ? 1 : 0,
      still: MediaQuery.disableAnimationsOf(context),
      stiffness: 420,
      damping: 26,
    ).controller;
    final ground = Surface.colorOf(context);
    return ScaleTransition(
      scale: there.drive(_AtLeastNothing()),
      child: DecoratedBox(
        decoration: BoxDecoration(color: ground, shape: BoxShape.circle),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.colors.brand,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: 32,
              child: Icon(
                Icons.add_rounded,
                size: 22,
                color: context.colors.onBrand,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lights the square up while a file is over the window.
class _DropLight extends HookWidget {
  const _DropLight({required this.shown, required this.radius});

  final bool shown;
  final double radius;

  /// How far the dashes stand around it.
  static const _around = 7.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final there = useSpringTo(
      shown ? 1 : 0,
      still: still,
      stiffness: 420,
      damping: 30,
    ).controller;
    final colors = context.colors;
    return AnimatedBuilder(
      animation: there,
      builder: (context, _) {
        final lit = clampDouble(there.value, 0, 1);
        if (lit == 0) return const SizedBox.shrink();
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              left: -_around,
              top: -_around,
              right: -_around,
              bottom: -_around,
              child: CustomPaint(
                painter: DashesPainter(
                  color: colors.contentBrand.withValues(alpha: lit),
                  radius: radius + _around,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.brand.withValues(alpha: 0.86 * lit),
                  borderRadius: BorderRadius.circular(radius),
                ),
                child: Transform.translate(
                  offset: Offset(0, still ? 0 : -14 * (1 - there.value)),
                  child: Icon(
                    Icons.south_rounded,
                    size: 44,
                    color: colors.onBrand.withValues(alpha: lit),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Moves and zooms the picture that [child] shows: by hand, by touch, with the
/// wheel or a trackpad, and with the keys.
class _Stage extends HookWidget {
  const _Stage({
    required this.draft,
    required this.focusNode,
    required this.child,
  });

  final PictureDraft draft;
  final FocusNode focusNode;
  final Widget child;

  /// How far a key moves it, in shares of the square, and how much it zooms.
  static const _step = 0.04;
  static const _closer = 1.12;

  @override
  Widget build(BuildContext context) {
    final focused = useState(false);
    final scale = useRef(1.0);
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut.direction(
          command: FieldCommands.changeValue,
          label: "Move the picture",
          priority: 2,
          onDirection: (_, way) => draft.move(switch (way) {
            TraversalDirection.left => const Offset(-_step, 0),
            TraversalDirection.right => const Offset(_step, 0),
            TraversalDirection.up => const Offset(0, -_step),
            TraversalDirection.down => const Offset(0, _step),
          }),
        ),
        ActionShortcut(
          command: BoardCommands.zoomIn,
          label: "Zoom in",
          priority: 2,
          onInvoke: (_) => draft.zoomBy(_closer),
        ),
        ActionShortcut(
          command: BoardCommands.zoomOut,
          label: "Zoom out",
          priority: 2,
          onInvoke: (_) => draft.zoomBy(1 / _closer),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, place) => Focus(
          focusNode: focusNode,
          onFocusChange: (inside) => focused.value = inside,
          child: Semantics(
            label: "Your picture. Drag it into place.",
            child: Listener(
              onPointerSignal: (signal) {
                if (signal is! PointerScrollEvent) return;
                // Or the page around it would scroll as well.
                GestureBinding.instance.pointerSignalResolver.register(
                  signal,
                  (_) => draft.zoomBy(exp(-signal.scrollDelta.dy / 400)),
                );
              },
              child: MouseRegion(
                cursor: draft.held
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    _Grip: GestureRecognizerFactoryWithHandlers<_Grip>(
                      _Grip.new,
                      (grip) => grip
                        ..onStart = (_) {
                          scale.value = 1;
                          draft.hold(held: true);
                          focusNode.requestFocus();
                        }
                        ..onUpdate = (details) {
                          draft
                            ..move(details.focalPointDelta / place.maxWidth)
                            ..zoomBy(details.scale / scale.value);
                          scale.value = details.scale;
                        }
                        ..onEnd = (_) => draft.hold(held: false),
                    ),
                  },
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        place.maxWidth * _roundness,
                      ),
                      border: focused.value
                          ? Border.all(
                              color: context.colors.focusRing,
                              width: 2,
                              strokeAlign: BorderSide.strokeAlignOutside,
                            )
                          : null,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Holds the picture from the first touch, so the page below never scrolls
/// away with it.
class _Grip extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    super.resolve(GestureDisposition.accepted);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    super.addAllowedPointerPanZoom(event);
    super.resolve(GestureDisposition.accepted);
  }
}

/// Their picture the way it lies in its square. A hand moves it at once, and
/// everything else glides.
class _OwnLogo extends HookWidget {
  const _OwnLogo({required this.draft, required this.picture});

  final PictureDraft draft;
  final OwnPicture picture;

  static const _glides = Duration(milliseconds: 160);

  @override
  Widget build(BuildContext context) {
    // It still shows while another one takes its place.
    final own = useMemoized(picture.clone, [picture]);
    useEffect(() => own.dispose, [own]);
    final last = useRef(draft.fit);
    if (draft.own == picture) last.value = draft.fit;
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<PictureFit>(
      tween: _FitTween(end: last.value),
      duration: draft.held || still ? Duration.zero : _glides,
      curve: Curves.easeOutCubic,
      builder: (context, fit, _) => LayoutBuilder(
        builder: (context, place) => ClipRRect(
          borderRadius: BorderRadius.circular(place.maxWidth * _roundness),
          child: CustomPaint(
            size: Size.infinite,
            painter: _LogoPainter(own, fit),
          ),
        ),
      ),
    );
  }
}

class _FitTween extends Tween<PictureFit> {
  _FitTween({super.end});

  @override
  PictureFit lerp(double t) => PictureFit.lerp(begin!, end!, t);
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.picture, this.fit);

  final OwnPicture picture;
  final PictureFit fit;

  @override
  void paint(Canvas canvas, Size size) =>
      picture.paint(canvas, Offset.zero & size, fit);

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.picture != picture || old.fit != fit;
}

/// Turns one picture over into the next.
class _Turning extends StatelessWidget {
  const _Turning({required this.id, required this.child});

  final Object id;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 460),
    switchInCurve: const Interval(0.35, 1, curve: Curves.easeOutBack),
    switchOutCurve: const Interval(0.65, 1, curve: Curves.easeIn),
    transitionBuilder: (child, turn) => AnimatedBuilder(
      animation: turn,
      child: child,
      builder: (context, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..rotateZ(0.5 * (1 - turn.value))
          ..scaleByDouble(max(0, turn.value), max(0, turn.value), 1, 1),
        child: child,
      ),
    ),
    child: KeyedSubtree(key: ValueKey(id), child: child),
  );
}

/// Lets what was there go before what comes in its place shows.
class _Swaps extends StatelessWidget {
  const _Swaps({
    required this.id,
    required this.alignment,
    required this.child,
  });

  final Object id;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 320),
    switchInCurve: const Interval(0.4, 1, curve: Curves.easeOut),
    switchOutCurve: const Interval(0.6, 1, curve: Curves.easeIn),
    layoutBuilder: (current, before) =>
        Stack(alignment: alignment, children: [...before, ?current]),
    child: KeyedSubtree(key: ValueKey(id), child: child),
  );
}

class _AtLeastNothing extends Animatable<double> {
  @override
  double transform(double t) => max(0, t);
}
