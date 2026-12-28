import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The player a person works with, and the X-ray: while it is on, whatever that
/// player selects in the game opens in this tab. It turns on with the first
/// player a person chooses, and then stays as they leave it.
class XRayCard extends HookConsumerWidget {
  const XRayCard({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follow = ref.watch(playerFollowProvider(scope));
    final chosen = ref.watch(chosenPlayerProvider(scope));
    final target = ref.watch(chosenTargetProvider(scope));
    final name = target?.name ?? chosen?.name;
    final on = follow.status == PlayerFollowStatus.following;
    final seen = _seen(ref, follow);
    final (:line, :tone) = _line(context, ref, follow, seen);
    final corners = BorderRadius.circular(context.shapes.large);
    _useLight(context, ref, follow.status);

    return _Scanner(
      on: on,
      flash: follow.pick?.occurrence,
      borderRadius: corners,
      builder: (context, xray) => Row(
        children: [
          Expanded(
            child: PlayerSelector(
              scope: scope,
              builder: (context, open) => Pressable(
                radius: context.shapes.large,
                onPressed: open,
                child: Padding(
                  padding: EdgeInsets.all(context.spacing.space2),
                  child: Row(
                    spacing: context.spacing.space3,
                    children: [
                      PlayerHead(name: name, xray: xray),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name ??
                                  (chosen == null
                                      ? "Choose a player"
                                      : "Your player"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.theme.textTheme.labelLarge
                                  ?.copyWith(
                                    color: context.colors.contentPrimary,
                                  ),
                            ),
                            ButtonLabel(
                              text: line,
                              rippling: false,
                              style: context.theme.textTheme.bodySmall!
                                  .copyWith(color: tone),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (target != null || follow.status != PlayerFollowStatus.idle)
            Padding(
              padding: EdgeInsetsDirectional.only(end: context.spacing.space2),
              child: Button.icon(
                label: _action(follow),
                tooltip: follow.label,
                command: GeneralCommands.followPlayer,
                icon: Icon(switch (follow.status) {
                  PlayerFollowStatus.idle => Icons.visibility_outlined,
                  PlayerFollowStatus.following => Icons.visibility_rounded,
                  PlayerFollowStatus.ended ||
                  PlayerFollowStatus.denied => Icons.visibility_off_outlined,
                }),
                selected: on,
                onPressed: follow.act,
              ),
            ),
        ],
      ),
    );
  }

  /// Sends the light over the panel when the X-ray goes on or off because a
  /// person asked for that.
  void _useLight(
    BuildContext context,
    WidgetRef ref,
    PlayerFollowStatus status,
  ) {
    useEffect(() {
      unawaited(XRayLight.load());
      return null;
    }, const []);
    final before = usePrevious(status);
    useEffect(() {
      final on = status == PlayerFollowStatus.following;
      final asked = ref.read(xRayProvider(scope).notifier).answered(on: on);
      final turned =
          before != null && on != (before == PlayerFollowStatus.following);
      if (!asked || !turned) return null;
      // The card has its place only after this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        PanelEffects.play(
          context,
          XRayLight(
            on: on,
            glow: context.colors.brand,
            ground: Theme.of(context).scaffoldBackgroundColor,
            brightness: Theme.of(context).brightness,
            corner: context.shapes.large,
          ),
        );
      });
      return null;
    }, [status]);
  }

  static String _action(PlayerFollow follow) => switch (follow.status) {
    PlayerFollowStatus.following => "Turn the X-ray off",
    _ => "Turn the X-ray on",
  };

  /// The name of the last thing the player selected.
  String? _seen(WidgetRef ref, PlayerFollow follow) {
    final id = follow.pick?.event.recordFields?["resource"]?.text;
    if (id == null) return null;
    return ref
        .watch(resourceAppearanceProvider(scope, skir.ResourceId(value: id)))
        ?.label;
  }

  /// What goes on, in as many words as a sidebar has room for.
  ({String line, Color tone}) _line(
    BuildContext context,
    WidgetRef ref,
    PlayerFollow follow,
    String? seen,
  ) {
    final quiet = context.colors.contentSecondary;
    final players = ref.watch(onlinePlayersProvider(scope));
    final chosen = ref.watch(chosenPlayerProvider(scope));
    if (chosen == null) {
      return (
        line: switch (players) {
          AsyncValue(:final error?) => "$error",
          AsyncValue(value: null) => "Looking who is online",
          AsyncValue(value: []) => "Nobody is online",
          AsyncValue(value: final players?) => "${players.length} online",
        },
        tone: quiet,
      );
    }
    if (ref.watch(chosenTargetProvider(scope)) == null) {
      final connections = (players.value ?? const <OnlinePlayer>[]).where(
        (player) => player.session.protagonist == chosen.player,
      );
      return connections.length > 1
          ? (line: "Choose a connection", tone: context.colors.contentWarning)
          : (line: "Not in the game", tone: quiet);
    }
    return switch (follow.status) {
      PlayerFollowStatus.idle => (line: "In the game", tone: quiet),
      PlayerFollowStatus.following => (
        line: seen == null ? "X-ray is on" : "Selected $seen",
        tone: context.colors.contentBrand,
      ),
      PlayerFollowStatus.ended => (
        line: "X-ray does not work here",
        tone: context.colors.contentWarning,
      ),
      PlayerFollowStatus.denied => (
        line: "X-ray is not allowed",
        tone: context.colors.contentWarning,
      ),
    };
  }
}

/// The plate of the card. When it turns [on], and while the mouse rests on it, a
/// light runs across it and shows what is below the surface. A new [flash]
/// lights all of it up once and sends the light across again.
class _Scanner extends HookWidget {
  const _Scanner({
    required this.on,
    required this.flash,
    required this.borderRadius,
    required this.builder,
  });

  final bool on;
  final Object? flash;
  final BorderRadius borderRadius;
  final Widget Function(
    BuildContext context,
    ValueListenable<(double, double)>? xray,
  )
  builder;

  /// How wide the light is, and where the head stands.
  static const _band = 46.0;
  static const _head = 32.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final scan = useAnimationController(
      duration: const Duration(milliseconds: 3200),
    );
    final power = useAnimationController(
      duration: const Duration(milliseconds: 360),
      initialValue: on ? 1 : 0,
    );
    final burst = useAnimationController(
      duration: const Duration(milliseconds: 900),
      initialValue: 1,
    );
    final hovered = useState(false);
    useEffect(() {
      on ? power.forward() : power.reverse();
      return null;
    }, [on]);
    final before = usePrevious(flash);
    useEffect(() {
      if (still) {
        scan.value = 1;
      } else if (on && hovered.value) {
        unawaited(scan.repeat());
      } else if (on) {
        // A light that is on its way crosses the card before it rests.
        unawaited(scan.forward(from: scan.isAnimating ? scan.value : 0));
      }
      return null;
    }, [on, still, hovered.value]);
    useEffect(() {
      if (flash == null || flash == before || still) return null;
      unawaited(burst.forward(from: 0));
      if (!hovered.value) unawaited(scan.forward(from: 0));
      return null;
    }, [flash]);
    final width = useRef<double>(0);
    final inset = context.spacing.space2;
    final band = useMemoized(
      () => _HeadBand(scan, power, () {
        final light = _lightAt(scan.value, width.value) - inset;
        return ((light - _band / 2) / _head, (light + _band / 2) / _head);
      }),
      [scan, power, inset],
    );
    useEffect(() => band.dispose, [band]);

    return MouseRegion(
      opaque: false,
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: LayoutBuilder(
        builder: (context, place) {
          width.value = place.maxWidth;
          return CustomPaint(
            painter: _PlatePainter(
              scan: scan,
              power: power,
              burst: burst,
              plate: GlidingSelection.colorOf(context),
              glow: context.colors.brand,
              radius: borderRadius.topLeft.x,
              lights: !still,
            ),
            child: builder(context, on && !still ? band : null),
          );
        },
      ),
    );
  }

  /// The light crosses the card in half of the time and then rests.
  static double _lightAt(double scan, double width) =>
      -_band +
      (width + 2 * _band) * Curves.easeInOutSine.transform(min(1, scan / 0.62));
}

class _HeadBand extends ChangeNotifier
    implements ValueListenable<(double, double)> {
  _HeadBand(this._scan, this._power, this._read) {
    _scan.addListener(notifyListeners);
  }

  final Animation<double> _scan;
  final Animation<double> _power;
  final (double, double) Function() _read;

  @override
  (double, double) get value => _power.value == 0 ? (0, 0) : _read();

  @override
  void dispose() {
    _scan.removeListener(notifyListeners);
    super.dispose();
  }
}

class _PlatePainter extends CustomPainter {
  _PlatePainter({
    required this.scan,
    required this.power,
    required this.burst,
    required this.plate,
    required this.glow,
    required this.radius,
    required this.lights,
  }) : super(repaint: Listenable.merge([scan, power, burst]));

  final Animation<double> scan;
  final Animation<double> power;
  final Animation<double> burst;
  final Color plate;
  final Color glow;
  final double radius;
  final bool lights;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(area, Radius.circular(radius));
    final flash = Curves.easeOut.transform(1 - burst.value);
    canvas.drawRRect(
      shape,
      Paint()
        ..color = Color.lerp(
          plate,
          Color.alphaBlend(glow.withValues(alpha: 0.16 + 0.3 * flash), plate),
          power.value,
        )!,
    );
    if (!lights || power.value == 0) return;
    canvas
      ..save()
      ..clipRRect(shape);
    final light = _Scanner._lightAt(scan.value, size.width);
    final band = Rect.fromCenter(
      center: Offset(light, size.height / 2),
      width: _Scanner._band * 2,
      height: size.height,
    );
    canvas
      ..drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: [
              glow.withValues(alpha: 0),
              glow.withValues(alpha: 0.3 * power.value),
              glow.withValues(alpha: 0),
            ],
          ).createShader(band),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PlatePainter old) =>
      old.plate != plate ||
      old.glow != glow ||
      old.radius != radius ||
      old.lights != lights;
}
