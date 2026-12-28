part of "route.dart";

/// How high a card is. Next to each other they stand, in one column they lie.
const _standingHeight = 172.0;
const _lyingHeight = 84.0;

/// A card that lies a little crooked, the way somebody put it down, and settles
/// when a person comes to it.
///
/// [identity] decides how crooked, so a card always lies the same way. [builder]
/// hears how settled it is, from 0 to 1, for what moves along with it. Without
/// [onPressed] it only shows something.
class _TiltedCard extends HookWidget {
  const _TiltedCard({
    required this.identity,
    required this.builder,
    this.label,
    this.onPressed,
    super.key,
  });

  final String identity;
  final Widget Function(BuildContext context, Animation<double> settled)
  builder;
  final String? label;
  final VoidCallback? onPressed;

  static const radius = 14.0;

  /// How wide a card may be before it lies straighter. The ends of a wide one
  /// would reach into its neighbours.
  static const _crooked = 230.0;

  /// Between a little and a little more than a degree, to either side.
  static double tiltOf(String identity) {
    final number = steadyNumberOf(identity);
    final size = 0.014 + (number >> 1) % 100 / 100 * 0.014;
    return number.isEven ? size : -size;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final focused = useState(false);
    final visited = hovered.value || focused.value;
    final settled = useSpringTo(
      visited || still ? 1 : 0,
      still: still,
      stiffness: 420,
      damping: 26,
    ).controller;
    final corners = BorderRadius.circular(radius);
    final colors = context.colors;
    // It becomes something to press when a request is accepted, and what is on
    // it goes on as it was.
    final face = useGlobalKey(debugLabel: "Organization card");
    final content = ClipRRect(
      key: face,
      borderRadius: corners,
      child: Surface(
        color: colors.surfaceRaised,
        foreground: colors.contentPrimary,
        secondaryForeground: colors.contentSecondary,
        child: Builder(builder: (context) => builder(context, settled)),
      ),
    );
    final card = onPressed == null
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceRaised,
              borderRadius: corners,
            ),
            child: content,
          )
        : Pressable(
            label: label,
            radius: radius,
            fill: colors.surfaceRaised,
            onPressed: onPressed,
            child: content,
          );
    final tilt = tiltOf(identity);
    return LayoutBuilder(
      builder: (context, place) => MouseRegion(
        onEnter: (_) => hovered.value = true,
        onExit: (_) => hovered.value = false,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (inside) => focused.value = inside,
          child: AnimatedBuilder(
            animation: settled,
            child: RepaintBoundary(child: card),
            builder: (context, child) => Transform(
              alignment: Alignment.center,
              transform:
                  Matrix4.translationValues(
                    0,
                    still ? 0 : -3 * settled.value,
                    0,
                  )..rotateZ(
                    tilt *
                        min(1, _crooked / place.maxWidth) *
                        (1 - settled.value),
                  ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: corners,
                  boxShadow: [
                    BoxShadow(
                      color: colors.shadow.withValues(
                        alpha: 0.1 * clampDouble(settled.value, 0, 1),
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a card of an organization looks like: a band in the color of its
/// picture, the picture over the edge of the band, and its name.
/// [end] stands in the corner of the band.
class _OrganizationFace extends HookWidget {
  const _OrganizationFace({
    required this.identity,
    required this.name,
    required this.logo,
    required this.color,
    required this.settled,
    this.end,
  });

  final String identity;
  final String name;
  final Widget Function(double size) logo;

  /// The color of its picture, see [logoColor].
  final AsyncValue<Color?> color;
  final Animation<double> settled;
  final Widget? end;

  static const _flows = Duration(milliseconds: 420);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final band = _useBand(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: band),
      duration: still ? Duration.zero : _flows,
      curve: Curves.easeInOut,
      builder: (context, fill, _) => LayoutBuilder(
        builder: (context, place) => place.maxHeight < _standingHeight
            ? _lying(context, fill!, band)
            : _standing(context, fill!, band),
      ),
    );
  }

  /// The color of the band. Until the picture is there it is no color yet, or
  /// the one before it, so it never goes through a color that means nothing.
  Color _useBand(BuildContext context) {
    final last = useRef<Color?>(null);
    final waiting = context.colors.surfaceEmphasized;
    if (Shimmer.shapesOnly(context)) return waiting;
    if (color.hasValue) {
      last.value = color.value ?? colorOfIdentity(identity);
    }
    return last.value?.bandIn(Theme.of(context).brightness) ?? waiting;
  }

  Widget _corner(Color fill, Widget? child) => Surface(
    color: fill,
    foreground: fill.onBand,
    secondaryForeground: fill.onBand,
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      child: child ?? const SizedBox.shrink(),
    ),
  );

  Widget _logo(BuildContext context, double size) {
    final tilt = -_TiltedCard.tiltOf(identity) * 4;
    return AnimatedBuilder(
      animation: settled,
      builder: (context, child) =>
          Transform.rotate(angle: tilt * (1 - settled.value), child: child),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Surface.colorOf(context),
          borderRadius: BorderRadius.circular(size * 0.26),
        ),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space1),
          child: logo(size - 8),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, Color band, {required TextAlign align}) {
    final style = Theme.of(context).textTheme.titleMedium!.copyWith(
      height: 1.25,
      color: band.readableOn(
        Surface.colorOf(context),
        contrast: identityTextContrast,
      ),
    );
    return Text(
      name,
      textAlign: align,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  Widget _standing(BuildContext context, Color fill, Color band) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 100,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 58,
              child: Shine(
                color: fill.onBand.withValues(alpha: 0.2),
                child: ColoredBox(color: fill),
              ),
            ),
            Positioned(top: 8, right: 8, child: _corner(fill, end)),
            Align(alignment: Alignment.bottomCenter, child: _logo(context, 80)),
          ],
        ),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: Center(child: _words(context, band, align: TextAlign.center)),
        ),
      ),
    ],
  );

  Widget _lying(BuildContext context, Color fill, Color band) => Stack(
    children: [
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: 48,
        child: ColoredBox(color: fill),
      ),
      Positioned(
        left: 14,
        top: 10,
        bottom: 10,
        child: Center(child: _logo(context, 60)),
      ),
      Positioned.fill(
        left: 86,
        right: 14,
        child: Row(
          children: [
            Expanded(child: _words(context, band, align: TextAlign.start)),
            _corner(Surface.colorOf(context), end),
          ],
        ),
      ),
    ],
  );
}

extension on Color {
  /// The same color, light or dark enough to read on a band of it.
  Color get onBand => readableOn(this, contrast: identityTextContrast);
}

/// The card of one [place].
class _PlaceCard extends ConsumerWidget {
  const _PlaceCard({required this.place, required this.onOpen, this.number});

  final OrganizationPlace place;
  final ValueChanged<skir.Organization> onOpen;

  /// The key that opens it, or null without one.
  final int? number;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Accepted(
    joined: place is JoinedPlace,
    child: AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      switchInCurve: Curves.easeOut,
      switchOutCurve: const Interval(0.5, 1),
      layoutBuilder: (current, before) =>
          Stack(fit: StackFit.expand, children: [...before, ?current]),
      child: switch (place) {
        JoinedPlace(:final organization) => _TiltedCard(
          key: const ValueKey("joined"),
          identity: place.id.id,
          label: place.name.formatted,
          onPressed: () => onOpen(organization),
          builder: (context, settled) => _OrganizationFace(
            identity: place.id.id,
            name: place.name.formatted,
            color: ref.watch(logoColorProvider(place.logoUrl)),
            logo: (size) => OrganizationLogo(
              logoUrl: place.logoUrl,
              size: size,
              borderRadius: size * 0.24,
            ),
            settled: settled,
            end: number == null ? null : _KeyNumber(number!),
          ),
        ),
        AskedPlace(:final request) => _WaitingPlace(
          key: const ValueKey("asked"),
          request: request,
        ),
      },
    ),
  );
}

/// The place an organization gets once somebody there says yes. It is still
/// empty: only its edge and a faint picture are there.
class _WaitingPlace extends HookConsumerWidget {
  const _WaitingPlace({required this.request, super.key});

  final skir.UserJoinRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.read(userJoinRequestsProvider.notifier);
    final takingBack = useButtonController();
    final now = useState(0);
    useTimer(const Duration(minutes: 1), (_) {
      now.value++;
      if (request.isExpired) requests.cleanupExpiredRequests();
    }, keys: [request]);

    final name = request.organizationName.formatted;
    final texts = Theme.of(context).textTheme;
    final quiet = context.colors.contentSecondary;
    final logo = Opacity(
      opacity: 0.5,
      child: OrganizationLogo(
        logoUrl: request.organizationLogoUrl,
        size: 44,
        borderRadius: 11,
      ),
    );
    final takeBack = Button.icon(
      label: "Take back your request",
      icon: const Icon(Icons.close_rounded),
      size: ButtonSize.small,
      command: ItemCommands.delete,
      hold: ButtonHold.light("You can always ask $name again."),
      controller: takingBack,
      // The request leaves at once, and this button with it.
      onPressed: () => tellingFailures(
        context,
        (told) => requests.cancelRequest(request.requestId, told: told),
        unsure: "No answer came. $name may still have your request.",
        placeStays: false,
      ),
    );
    Widget words(CrossAxisAlignment align) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      spacing: context.spacing.space1,
      children: [
        Text(
          "You asked $name",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: texts.titleSmall!.copyWith(color: quiet),
        ),
        Text(
          request.timeToAnswer,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: texts.bodySmall!.copyWith(color: quiet),
        ),
      ],
    );
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Take back your request",
          priority: 2,
          onInvoke: (_) => takingBack.press(),
        ),
      ],
      child: CustomPaint(
        foregroundPainter: DashesPainter(
          color: quiet.withValues(alpha: 0.45),
          radius: _TiltedCard.radius,
        ),
        child: LayoutBuilder(
          builder: (context, place) => place.maxHeight < _standingHeight
              ? Padding(
                  padding: const EdgeInsets.only(left: 22, right: 10),
                  child: Row(
                    children: [
                      logo,
                      SizedBox(width: context.spacing.space5),
                      Expanded(child: words(CrossAxisAlignment.start)),
                      takeBack,
                    ],
                  ),
                )
              : Stack(
                  children: [
                    Center(
                      child: Padding(
                        padding: EdgeInsets.all(context.spacing.space3),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: context.spacing.space3,
                          children: [logo, words(CrossAxisAlignment.center)],
                        ),
                      ),
                    ),
                    Positioned(top: 8, right: 8, child: takeBack),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The key that opens a card.
class _KeyNumber extends StatelessWidget {
  const _KeyNumber(this.number);

  final int number;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: context.spacing.space5,
      child: Text(
        "$number",
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleSmall!
            .copyWith(color: Surface.foregroundOf(context)),
      ),
    ),
  );
}

/// Lets [child] hop once when somebody said yes.
class _Accepted extends HookWidget {
  const _Accepted({required this.joined, required this.child});

  final bool joined;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hop = useAnimationController(
      duration: const Duration(milliseconds: 620),
    );
    final before = usePrevious(joined);
    final still = MediaQuery.disableAnimationsOf(context);
    useEffect(() {
      if (joined && before == false && !still) unawaited(hop.forward(from: 0));
      return null;
    }, [joined]);
    return AnimatedBuilder(
      animation: hop,
      child: child,
      builder: (context, child) {
        final time = hop.value;
        final wave = sin(time * pi * 3) * pow(1 - time, 2);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..translateByDouble(0, -10 * wave.abs(), 0, 1)
            ..rotateZ(0.035 * wave)
            ..scaleByDouble(1 + 0.05 * wave.abs(), 1 + 0.05 * wave.abs(), 1, 1),
          child: child,
        );
      },
    );
  }
}
