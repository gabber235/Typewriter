part of "route.dart";

/// Where an invite link leads. It tells a person that somebody wants them
/// there, and opens the invite once they say so.
///
/// Only using an invite tells whose it is, so the letter stays closed until
/// then.
@RoutePage()
class InvitePage extends HookConsumerWidget {
  const InvitePage({@PathParam("code") required this.code, super.key});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      authSessionProvider.select((session) => session.value?.user != null),
    );
    // Another link on the same page is another invite.
    final opened = useMemoized(() => ValueNotifier<_Opened?>(null), [code]);
    useListenable(opened);
    final current = useRef(opened)..value = opened;
    final opening = useState(false);
    final answer = switch (opened.value?.waitsOn.firstWhereOrNull(
      (it) => _isIn(ref, it),
    )) {
      final organization? => _Opened(_InviteState.letIn, organization),
      null => opened.value,
    };
    if (signedIn) ref.watch(userJoinRequestsProvider);
    final scene = _Scene(answer ?? _Opened.closed, signedIn: signedIn);
    final change = _useChange(scene);
    final shown = change.shown;

    Future<void> signIn() async {
      try {
        // A browser comes back to this page.
        await ref.read(authProvider.notifier).signIn();
      } on Object catch (error) {
        debugPrint("Signing in failed: ${error.runtimeType}");
        throw const ToldFailure("Could not sign in. Please try again.");
      }
    }

    Future<void> open() async {
      final requests = ref.read(userJoinRequestsProvider.notifier);
      final slow = Timer(_slow, () => opening.value = true);
      _Opened next;
      try {
        next = _Opened.of(
          await tellingFailures(
            context,
            (told) => requests.requestToJoin(code, told: told),
            unsure: _unsureWhetherAsked,
          ),
        );
      } on JoinRefusal catch (refusal) {
        next = _Opened.refused(
          refusal,
          waiting: [
            for (final request
                in ref.read(userJoinRequestsProvider).value ?? [])
              _organizationOf(request),
          ],
        );
      } finally {
        slow.cancel();
        if (context.mounted) opening.value = false;
      }
      if (!context.mounted || current.value != opened) return;
      opened.value = next;
      // The button is busy until it says what comes next.
      await change.turned();
    }

    void home() => unawaited(context.router.replaceAll([const IndexRoute()]));
    void enter(skir.Organization organization) => unawaited(
      context.router.replaceAll([
        const IndexRoute(),
        OrganizationRoute(organizationId: organization.organizationId.id),
      ]),
    );

    return _EntryScaffold(
      child: _Middle(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: min(400, MediaQuery.sizeOf(context).height * 0.46),
                child: TypewriterCharacter(
                  doing: opening.value
                      ? TypewriterAct.writing
                      : shown.state.act,
                  page: switch (scene) {
                    _Scene(state: _InviteState.closed) => const _Paper(
                      key: ValueKey("letter"),
                      child: _Letter(),
                    ),
                    _Scene(:final organization?) => _Paper(
                      key: ValueKey(organization.organizationId),
                      child: SizedBox(
                        height: _standingHeight,
                        child: _InvitedCard(organization),
                      ),
                    ),
                    _ => null,
                  },
                ),
              ),
              SizedBox(height: context.spacing.space5),
              _InviteWords(scene: scene, shown: shown, there: change.there),
              SizedBox(height: context.spacing.space4),
              // One button for all of them, so it goes on from what it says.
              _InviteAction(
                label: shown.action,
                // Once the answer is there it says that, or a quick one would
                // make it small and then large.
                busyLabel: scene == shown ? shown.busyAction : scene.action,
                onPressed: switch (shown) {
                  _Scene(state: _InviteState.closed, signedIn: false) => signIn,
                  _Scene(state: _InviteState.closed) => open,
                  _Scene(state: _InviteState.letIn, :final organization?) =>
                    () => enter(organization),
                  _ => home,
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// An answer that takes longer than this has the typewriter work on it.
  static const _slow = Duration(milliseconds: 400);

  static bool _isIn(WidgetRef ref, skir.Organization organization) =>
      (ref
          .watch(organizationsProvider)
          .value
          ?.any((it) => it.organizationId == organization.organizationId) ??
      false);
}

/// What came out of the invite.
@immutable
final class _Opened {
  _Opened(this.state, [this.organization])
    : waitsOn = [if (state == _InviteState.asked) ?organization];

  /// The person asked before. The server does not tell whom, so it is one of
  /// those the person is [waiting] for.
  _Opened.askedBefore(List<skir.Organization> waiting)
    : state = _InviteState.alreadyAsked,
      organization = waiting.singleOrNull,
      waitsOn = waiting;

  factory _Opened.of(JoinAnswer answer) => switch (answer) {
    JoinAsked(:final request) => _Opened(
      _InviteState.asked,
      _organizationOf(request),
    ),
    JoinLetIn(:final member) => _Opened(
      _InviteState.letIn,
      organizationToShow(
        organizationId: member.organizationId,
        name: member.organizationName,
        logoUrl: member.organizationLogoUrl ?? "",
      ),
    ),
  };

  factory _Opened.refused(
    JoinRefusal refusal, {
    required List<skir.Organization> waiting,
  }) => switch (refusal) {
    JoinRefusal.gone || JoinRefusal.noRole => _Opened(_InviteState.gone),
    JoinRefusal.alreadyMember => _Opened(_InviteState.alreadyIn),
    JoinRefusal.alreadyAsked => _Opened.askedBefore(waiting),
    JoinRefusal.waitsForTooMany => _Opened(_InviteState.waitsForTooMany),
  };

  static final closed = _Opened(_InviteState.closed);

  final _InviteState state;

  /// Whose invite it is, once that is known.
  final skir.Organization? organization;

  /// Who may still say yes while the page is open.
  final List<skir.Organization> waitsOn;
}

skir.Organization _organizationOf(skir.UserJoinRequest request) =>
    organizationToShow(
      organizationId: request.organizationId,
      name: request.organizationName,
      logoUrl: request.organizationLogoUrl,
    );

/// All that the page says and does at one moment.
@immutable
final class _Scene {
  _Scene(_Opened opened, {required this.signedIn})
    : state = opened.state,
      organization = opened.organization;

  final _InviteState state;
  final skir.Organization? organization;
  final bool signedIn;

  String get _name => organization?.name.formatted ?? "";
  bool get _mustSignIn => state == _InviteState.closed && !signedIn;

  String get title => state.title(_name);

  String get text => _mustSignIn
      ? "Sign in to open it. Your team builds quests, conversations and "
            "cutscenes for its Minecraft server here."
      : state.text;

  String get action => switch (state) {
    _ when _mustSignIn => "Sign in",
    _InviteState.closed => "Accept the invite",
    _InviteState.letIn => "Go to $_name",
    _ => "Your organizations",
  };

  String? get busyAction => switch (state) {
    _ when _mustSignIn => "Signing in",
    _InviteState.closed => "Opening",
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is _Scene &&
      other.state == state &&
      other.signedIn == signedIn &&
      other.organization?.organizationId == organization?.organizationId;

  @override
  int get hashCode =>
      Object.hash(state, signedIn, organization?.organizationId);
}

/// One scene that makes room for the next.
///
/// Title and paper know themselves how to leave and arrive, and begin at once.
/// All else follows [shown], which turns once the text of the scene before is
/// gone. The text then comes last. It can turn around at any moment.
@immutable
final class _Change {
  const _Change(this.shown, this.there, this.turned);

  final _Scene shown;

  /// How much of the text is there.
  final Animation<double> there;

  /// Waits until the next scene is [shown].
  final Future<void> Function() turned;
}

_Change _useChange(_Scene scene) {
  final still = MediaQuery.disableAnimationsOf(useContext());
  final there = useAnimationController(
    duration: const Duration(milliseconds: 620),
    reverseDuration: const Duration(milliseconds: 260),
    initialValue: 1,
  );
  final shown = useState(scene);
  final waiting = useRef<Completer<void>?>(null);
  void turn() {
    shown.value = scene;
    waiting.value?.complete();
    waiting.value = null;
  }

  useEffect(
    () =>
        () => waiting.value?.complete(),
    const [],
  );
  useEffect(() {
    if (still) {
      turn();
      there.value = 1;
      return null;
    }
    if (shown.value == scene) {
      unawaited(there.forward());
      return null;
    }
    void gone(AnimationStatus status) {
      if (!status.isDismissed) return;
      turn();
      unawaited(there.forward());
    }

    there.addStatusListener(gone);
    unawaited(there.reverse());
    return () => there.removeStatusListener(gone);
  }, [scene, still]);
  return _Change(
    shown.value,
    there,
    () => (waiting.value ??= Completer<void>()).future,
  );
}

enum _InviteState {
  closed(
    TypewriterAct.idle,
    "Some organizations let you in at once. Others answer you first.",
  ),
  asked(
    TypewriterAct.waiting,
    "Somebody there still has to say yes. You can close this page, your "
    "organizations show the answer.",
  ),
  letIn(TypewriterAct.succeeded, "Your team is waiting for you."),
  gone(
    TypewriterAct.sad,
    "It ran out, was already used or was taken back. Ask whoever sent it for "
    "a new link.",
  ),
  alreadyIn(
    TypewriterAct.proud,
    "This invite is for an organization you are part of. You find it with your "
    "other organizations.",
  ),
  alreadyAsked(
    TypewriterAct.waiting,
    "You used an invite of this organization before. Somebody there still has "
    "to say yes.",
  ),
  waitsForTooMany(
    TypewriterAct.worried,
    "You can ask to join ${UserJoinRequests.mostPending} organizations at a "
    "time. Take a request back or wait for an answer, then open this link "
    "again.",
  );

  const _InviteState(this.act, this.text);

  final TypewriterAct act;
  final String text;

  /// Whether the invite did not do what the person came for. Being in already,
  /// or waiting for an answer, is only good to know.
  bool get failed => this == gone || this == waitsForTooMany;

  String title(String organization) => switch (this) {
    closed => "You are invited",
    asked => "$organization has your request",
    letIn => "Welcome to $organization",
    gone => "This invite no longer works",
    alreadyIn => "You are already in",
    alreadyAsked when organization.isEmpty => "They still have your request",
    alreadyAsked => "$organization still has your request",
    waitsForTooMany =>
      "You have ${UserJoinRequests.mostPending} unanswered join requests",
  };
}

/// What the page says. The text keeps its room, so the button below stands
/// still, and glides along with a title that needs another line.
class _InviteWords extends StatelessWidget {
  const _InviteWords({
    required this.scene,
    required this.shown,
    required this.there,
  });

  final _Scene scene;
  final _Scene shown;
  final Animation<double> there;

  /// The text waits for the beginning of the title.
  static final _comes = CurveTween(
    curve: const Interval(0.4, 1, curve: Curves.easeInOut),
  );

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final title = context.isMobile
        ? texts.headlineSmall!
        : texts.headlineLarge!;
    return DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: Column(
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: ChangingSize(
              duration: const Duration(milliseconds: 320),
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: double.infinity,
                child: TypedText.told(
                  scene.title,
                  style: scene.state.failed
                      ? title.copyWith(color: context.colors.contentDanger)
                      : title,
                ),
              ),
            ),
          ),
          SizedBox(height: context.spacing.space3),
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(76),
            child: FadeTransition(
              opacity: there.drive(_comes),
              child: Text(
                shown.text,
                style: texts.bodyLarge!.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The one thing to do on the page.
class _InviteAction extends HookWidget {
  const _InviteAction({
    required this.label,
    required this.onPressed,
    this.busyLabel,
  });

  final String label;
  final String? busyLabel;
  final FutureOr<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final pressing = useButtonController();
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.mainAction,
          label: label,
          priority: 1,
          onInvoke: (_) => pressing.press(),
        ),
      ],
      child: Button(
        label: label,
        busyLabel: busyLabel,
        strength: ButtonStrength.solid,
        size: ButtonSize.large,
        command: ItemCommands.mainAction,
        controller: pressing,
        autofocus: true,
        onPressed: onPressed,
      ),
    );
  }
}

/// The invite before it is opened: a closed envelope. Whose it is only shows
/// once it is used.
class _Letter extends StatelessWidget {
  const _Letter();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 132,
    child: CustomPaint(
      painter: _EnvelopePainter(
        seal: context.colors.contentBrand,
        corners: context.shapes.mediumRadius,
      ),
    ),
  );
}

class _EnvelopePainter extends CustomPainter {
  const _EnvelopePainter({required this.seal, required this.corners});

  final Color seal;
  final Radius corners;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(Offset.zero & size, corners);
    final tip = Offset(size.width / 2, size.height * 0.5);
    final flap = Path()
      ..moveTo(0, 6)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(size.width, 6)
      ..lineTo(size.width, 0)
      ..lineTo(0, 0)
      ..close();
    canvas
      ..save()
      ..clipRRect(body)
      ..drawColor(_PaperColors.envelope, BlendMode.src)
      ..drawPath(flap, Paint()..color = _PaperColors.flap)
      ..restore()
      ..drawCircle(tip, 15, Paint()..color = seal)
      ..drawCircle(
        tip,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _PaperColors.pressed,
      );
  }

  @override
  bool shouldRepaint(_EnvelopePainter old) =>
      old.seal != seal || old.corners != corners;
}

/// The card of the organization that sent the invite.
class _InvitedCard extends ConsumerWidget {
  const _InvitedCard(this.organization);

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = organization.organizationId.id;
    return _TiltedCard(
      identity: identity,
      builder: (context, settled) => _OrganizationFace(
        identity: identity,
        name: organization.name.formatted,
        color: ref.watch(logoColorProvider(organization.logoUrl)),
        logo: (size) => OrganizationLogo(
          logoUrl: organization.logoUrl,
          size: size,
          borderRadius: size * 0.24,
        ),
        settled: settled,
      ),
    );
  }
}
