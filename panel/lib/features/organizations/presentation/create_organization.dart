part of "route.dart";

/// The organization a person is making: its name and its picture. Whatever
/// shows a part of it shares this one.
class _Draft {
  final name = TextEditingController();
  final drawn = ValueNotifier(generateOrganizationIconUrl(_anySeed()));

  /// The person's own picture, which goes before the drawn one.
  final own = ValueNotifier<String?>(null);

  /// The picture they chose and still place in its square. [_PlacePicture]
  /// disposes it.
  final placing = ValueNotifier<ui.Image?>(null);

  late final changes = Listenable.merge([name, drawn, own, placing]);

  String get picture => own.value ?? drawn.value;

  static String _anySeed() => Random().nextInt(1000000).toString();

  /// The old one stays until the new one is there, so nothing blinks.
  Future<void> drawAnother(BuildContext context) async {
    final next = generateOrganizationIconUrl(_anySeed());
    await _load(next, context);
    if (context.mounted) drawn.value = next;
  }

  Future<void> use(String picture, BuildContext context) async {
    await _load(picture, context);
    if (!context.mounted) return;
    own.value = picture;
    stopPlacing();
  }

  static Future<void> _load(String picture, BuildContext context) =>
      precacheImage(organizationPicture(picture), context, onError: (_, _) {});

  void stopPlacing() => placing.value = null;

  /// Begins anew, for the next organization.
  void restart() {
    name.clear();
    own.value = null;
    drawn.value = generateOrganizationIconUrl(_anySeed());
  }

  void dispose() {
    name.dispose();
    drawn.dispose();
    own.dispose();
    placing.dispose();
  }
}

_Draft _useDraft() {
  final draft = useMemoized(_Draft.new);
  useEffect(() => draft.dispose, [draft]);
  useListenable(draft.changes);
  return draft;
}

/// Makes a new organization in a popup or sheet, with its card above it.
class _CreateCard extends HookWidget {
  const _CreateCard({required this.onCreated});

  final ValueChanged<skir.RecordId> onCreated;

  @override
  Widget build(BuildContext context) {
    final draft = _useDraft();
    final placing = draft.placing.value;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      child: placing != null
          ? _PlacePicture(
              draft: draft,
              picture: placing,
              beside: Button(label: "Back", onPressed: draft.stopPlacing),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PieceOfPage(
                  child: SizedBox(
                    width: 212,
                    height: _standingHeight,
                    child: _DraftCard(draft),
                  ),
                ),
                SizedBox(height: context.spacing.space4),
                _DraftForm(draft: draft, onCreated: onCreated),
              ],
            ),
    );
  }
}

/// The card the organization is going to have.
class _DraftCard extends StatelessWidget {
  const _DraftCard(this.draft);

  final _Draft draft;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft.changes,
    builder: (context, _) => ExcludeSemantics(
      child: _TiltedCard(
        identity: "new",
        builder: (context, settled) => _OrganizationFace(
          identity: "new",
          name: draft.name.text.isEmpty
              ? "Your organization"
              : draft.name.text.formatted,
          logoUrl: draft.picture,
          logo: (size) => _TurningPicture(
            url: draft.picture,
            child: OrganizationLogo(
              logoUrl: draft.picture,
              size: size,
              borderRadius: size * 0.24,
            ),
          ),
          settled: settled,
        ),
      ),
    ),
  );
}

/// Names the [draft], picks its picture and makes it.
class _DraftForm extends HookConsumerWidget {
  const _DraftForm({required this.draft, required this.onCreated});

  final _Draft draft;
  final ValueChanged<skir.RecordId> onCreated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creating = useButtonController();
    final needs = organizationNameNeeds(draft.name.text);

    Future<void> create() async {
      final id = await ref
          .read(organizationsProvider.notifier)
          .createOrganization(name: draft.name.text, logoUrl: draft.picture);
      if (context.mounted) onCreated(id);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PictureChoice(draft),
        SizedBox(height: context.spacing.space4),
        EditorTextField(
          controller: draft.name,
          autofocus: true,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name",
          semanticHint: needs ?? _nameStays,
          look: const FieldLook(hint: "Name"),
          onSubmitted: (_) => creating.press(),
        ),
        _SteadyHelp(
          needs ?? _nameStays,
          others: const [organizationNameRule, _nameStays],
        ),
        SizedBox(height: context.spacing.space4),
        Button(
          label: "Create",
          strength: ButtonStrength.solid,
          size: ButtonSize.large,
          busyLabel: "Creating",
          controller: creating,
          onPressed: needs == null ? create : null,
        ),
      ],
    );
  }

  static const _nameStays = "You cannot rename it later yet.";
}

/// The help below a field, with the room that the longest of it and [others]
/// takes. Nothing below it moves when it says something else.
class _SteadyHelp extends StatelessWidget {
  const _SteadyHelp(this.help, {required this.others});

  final String help;
  final List<String> others;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      children: [
        for (final other in others)
          Visibility.maintain(
            visible: false,
            child: FieldMessage(look: FieldLook(help: other)),
          ),
        FieldMessage(look: FieldLook(help: help)),
      ],
    ),
  );
}

/// Draws another picture, or takes one from the person where that is possible.
class _PictureChoice extends ConsumerWidget {
  const _PictureChoice(this.draft);

  final _Draft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pictures = ref.watch(ownPicturesProvider);
    final hasOwn = draft.own.value != null;

    Future<void> choose() async {
      final file = await pictures!.choose();
      if (file == null) return;
      final picture = await readPicture(file);
      if (context.mounted) {
        draft.placing.value = picture;
      } else {
        picture.dispose();
      }
    }

    return Row(
      spacing: context.spacing.space2,
      children: [
        Expanded(
          child: hasOwn
              ? Button(
                  label: "Remove yours",
                  icon: const Icon(Icons.undo_rounded),
                  size: ButtonSize.small,
                  onPressed: () => draft.own.value = null,
                )
              : Button(
                  label: "Draw another",
                  icon: const Icon(Icons.casino_outlined),
                  size: ButtonSize.small,
                  onPressed: () => draft.drawAnother(context),
                ),
        ),
        if (pictures != null)
          Expanded(
            child: Button(
              label: hasOwn ? "Change" : "Use your own",
              icon: const Icon(Icons.add_photo_alternate_outlined),
              tooltip: "A PNG, JPG or WebP of 5 MB or less",
              size: ButtonSize.small,
              onPressed: choose,
            ),
          ),
      ],
    );
  }
}

/// Lets a person move and zoom their [picture] until the square shows what they
/// want, and stores that.
class _PlacePicture extends HookConsumerWidget {
  const _PlacePicture({
    required this.draft,
    required this.picture,
    this.beside,
  });

  final _Draft draft;
  final ui.Image picture;

  /// Stands beside the button that uses the picture.
  final Widget? beside;

  /// How far a key moves it, in shares of the square.
  static const _step = 0.04;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // It still shows while its page leaves.
    useEffect(() => picture.dispose, [picture]);
    final fit = useState(const PictureFit());
    final storing = useButtonController();
    useListenable(storing);
    final size = Size(picture.width.toDouble(), picture.height.toDouble());

    Future<void> store() async {
      final String stored;
      try {
        stored = await ref
            .read(ownPicturesProvider)!
            .store(await cutPicture(picture, fit.value));
      } on Object catch (error) {
        debugPrint("Storing a picture failed: ${error.runtimeType}");
        throw const ToldFailure(
          "Your picture did not upload. Try again, or go back and use a drawn "
          "one.",
        );
      }
      if (context.mounted) await draft.use(stored, context);
    }

    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Back",
          priority: 0,
          onInvoke: (_) {
            if (!storing.running) draft.stopPlacing();
          },
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PictureStage(
            picture: picture,
            fit: fit.value,
            onMoved: (shift) => fit.value = fit.value.moved(shift, size),
            onZoomed: (by) =>
                fit.value = fit.value.zoomed(fit.value.zoom * by, size),
            step: _step,
          ),
          SizedBox(height: context.spacing.space3),
          Slider(
            value: fit.value.zoom,
            range: const SliderRange(1, PictureFit.closest),
            display: (zoom) => "${(zoom * 100).round()}%",
            typedUnit: 0.01,
            semanticLabel: "Zoom",
            onChanged: storing.running
                ? null
                : (zoom) => fit.value = fit.value.zoomed(zoom, size),
          ),
          SizedBox(height: context.spacing.space4),
          Row(
            spacing: context.spacing.space2,
            children: [
              ?beside,
              Expanded(
                child: Button(
                  label: "Use this picture",
                  strength: ButtonStrength.solid,
                  busyLabel: "Uploading",
                  controller: storing,
                  onPressed: store,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The [picture] under a window in the shape of a logo. A person drags it, or
/// moves it with the direction keys.
class _PictureStage extends HookWidget {
  const _PictureStage({
    required this.picture,
    required this.fit,
    required this.onMoved,
    required this.onZoomed,
    required this.step,
  });

  final ui.Image picture;
  final PictureFit fit;
  final ValueChanged<Offset> onMoved;
  final ValueChanged<double> onZoomed;
  final double step;

  static const _height = 264.0;
  static const _window = 208.0;

  @override
  Widget build(BuildContext context) {
    final focused = useState(false);
    final zoomBefore = useRef(1.0);
    final corners = BorderRadius.circular(_TiltedCard.radius);
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut.direction(
          command: FieldCommands.changeValue,
          label: "Move the picture",
          priority: 2,
          onDirection: (_, way) => onMoved(switch (way) {
            TraversalDirection.left => Offset(-step, 0),
            TraversalDirection.right => Offset(step, 0),
            TraversalDirection.up => Offset(0, -step),
            TraversalDirection.down => Offset(0, step),
          }),
        ),
      ],
      child: Focus(
        autofocus: true,
        onFocusChange: (inside) => focused.value = inside,
        child: Semantics(
          label: "Your picture. Drag it into place.",
          child: Listener(
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent) {
                onZoomed(exp(-signal.scrollDelta.dy / 400));
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                onScaleStart: (_) => zoomBefore.value = 1,
                onScaleUpdate: (details) {
                  onMoved(details.focalPointDelta / _window);
                  if (details.scale != zoomBefore.value) {
                    onZoomed(details.scale / zoomBefore.value);
                    zoomBefore.value = details.scale;
                  }
                },
                child: Container(
                  height: _height,
                  foregroundDecoration: focused.value
                      ? BoxDecoration(
                          borderRadius: corners,
                          border: Border.all(
                            color: context.colors.focusRing,
                            width: 2,
                          ),
                        )
                      : null,
                  child: ClipRRect(
                    borderRadius: corners,
                    child: CustomPaint(
                      size: const Size(double.infinity, _height),
                      painter: _StagePainter(
                        picture: picture,
                        fit: fit,
                        ground: context.colors.canvas,
                        window: _window,
                      ),
                    ),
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

class _StagePainter extends CustomPainter {
  const _StagePainter({
    required this.picture,
    required this.fit,
    required this.ground,
    required this.window,
  });

  final ui.Image picture;
  final PictureFit fit;
  final Color ground;
  final double window;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    final square = fit.squareOf(whole);
    final frame = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: window,
      height: window,
    );
    final scale = window / square.width;
    canvas
      ..drawColor(ground, BlendMode.src)
      ..drawImageRect(
        picture,
        Offset.zero & whole,
        (frame.topLeft - square.topLeft * scale) & (whole * scale),
        Paint()..filterQuality = FilterQuality.medium,
      )
      // What the logo leaves out stays visible, but steps back.
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(
            RRect.fromRectAndRadius(frame, Radius.circular(window * 0.24)),
          ),
        Paint()..color = ground.withValues(alpha: 0.72),
      );
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.picture != picture ||
      old.fit != fit ||
      old.ground != ground ||
      old.window != window;
}

/// A little of the page the card is going to lie on.
class _PieceOfPage extends StatelessWidget {
  const _PieceOfPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(_TiltedCard.radius),
    child: ColoredBox(
      color: context.colors.canvas,
      child: _Dotted(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: context.spacing.space5),
          child: Center(child: child),
        ),
      ),
    ),
  );
}

/// Turns one picture over into the next.
class _TurningPicture extends StatelessWidget {
  const _TurningPicture({required this.url, required this.child});

  final String url;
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
    child: KeyedSubtree(key: ValueKey(url), child: child),
  );
}
