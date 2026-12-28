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
    final user = ref.watch(authSessionProvider).value?.user;
    final opened = useState<_Opened?>(null);
    final answer = switch (opened.value) {
      final asked? when _isIn(ref, asked.organization) => _Opened(
        _InviteState.letIn,
        asked.organization,
      ),
      final opened => opened,
    };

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
      final _Opened next;
      try {
        next = _Opened.of(
          await ref.read(userJoinRequestsProvider.notifier).requestToJoin(code),
        );
      } on JoinRefusal catch (refusal) {
        if (context.mounted) opened.value = _Opened.refused(refusal);
        return;
      }
      if (context.mounted) opened.value = next;
    }

    void home() => unawaited(context.router.replaceAll([const IndexRoute()]));
    void enter(skir.Organization organization) => unawaited(
      context.router.replaceAll([
        const IndexRoute(),
        OrganizationRoute(organizationId: organization.organizationId.id),
      ]),
    );

    if (user != null) ref.watch(userJoinRequestsProvider);
    final state = answer?.state ?? _InviteState.closed;
    final organization = answer?.organization;
    final name = organization?.name.formatted ?? "";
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
                  doing: state.act,
                  page: switch (state) {
                    _InviteState.closed => _Paper(
                      key: const ValueKey("letter"),
                      child: _Letter(to: user?.name),
                    ),
                    _ when organization != null => _Paper(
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
              _InviteWords(
                title: state.title(name),
                text: state == _InviteState.closed && user == null
                    ? "Sign in to open it. Your team builds quests, "
                          "conversations and cutscenes for its Minecraft "
                          "server here."
                    : state.text,
              ),
              SizedBox(height: context.spacing.space4),
              switch (state) {
                _InviteState.closed when user == null => _InviteAction(
                  key: const ValueKey("sign in"),
                  label: "Sign in",
                  busyLabel: "Signing in",
                  onPressed: signIn,
                ),
                _InviteState.closed => _InviteAction(
                  key: const ValueKey("open"),
                  label: "Accept the invite",
                  busyLabel: "Opening",
                  onPressed: open,
                ),
                _InviteState.letIn => _InviteAction(
                  key: const ValueKey("enter"),
                  label: "Go to $name",
                  onPressed: () => enter(organization!),
                ),
                _ => _InviteAction(
                  key: const ValueKey("home"),
                  label: "Your organizations",
                  onPressed: home,
                ),
              },
            ],
          ),
        ),
      ),
    );
  }

  static bool _isIn(WidgetRef ref, skir.Organization? organization) =>
      organization != null &&
      (ref
              .watch(organizationsProvider)
              .value
              ?.any((it) => it.organizationId == organization.organizationId) ??
          false);
}

/// What came out of the invite.
@immutable
final class _Opened {
  const _Opened(this.state, [this.organization]);

  factory _Opened.of(JoinAnswer answer) => switch (answer) {
    JoinAsked(:final request) => _Opened(
      _InviteState.asked,
      organizationToShow(
        organizationId: request.organizationId,
        name: request.organizationName,
        logoUrl: request.organizationLogoUrl,
      ),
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

  factory _Opened.refused(JoinRefusal refusal) => _Opened(switch (refusal) {
    JoinRefusal.gone || JoinRefusal.noRole => _InviteState.gone,
    JoinRefusal.alreadyMember => _InviteState.alreadyIn,
    JoinRefusal.alreadyAsked => _InviteState.alreadyAsked,
    JoinRefusal.waitsForTooMany => _InviteState.waitsForTooMany,
  });

  final _InviteState state;

  /// Whose invite it is, once that is known.
  final skir.Organization? organization;
}

enum _InviteState {
  closed(
    TypewriterAct.idle,
    "Some teams let you in at once. Others answer you first.",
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
    "This invite is for a team you are part of. You find it with your "
    "organizations.",
  ),
  alreadyAsked(
    TypewriterAct.waiting,
    "You used an invite of this team before. Somebody there still has to say "
    "yes.",
  ),
  waitsForTooMany(
    TypewriterAct.worried,
    "You can wait for ${UserJoinRequests.mostPending} teams at once. Take one "
    "request back, then open this link again.",
  );

  const _InviteState(this.act, this.text);

  final TypewriterAct act;
  final String text;

  String title(String organization) => switch (this) {
    closed => "You are invited",
    asked => "$organization has your request",
    letIn => "Welcome to $organization",
    gone => "This invite no longer works",
    alreadyIn => "You are already in",
    alreadyAsked => "They have your request",
    waitsForTooMany => "You wait for ${UserJoinRequests.mostPending} answers",
  };
}

/// Title and text keep their room, so the button below never moves.
class _InviteWords extends StatelessWidget {
  const _InviteWords({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: Column(
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: TypedText.told(
              title,
              style: context.isMobile
                  ? texts.headlineSmall
                  : texts.headlineLarge,
            ),
          ),
          SizedBox(height: context.spacing.space3),
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(76),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              layoutBuilder: (current, before) => Stack(
                alignment: Alignment.topCenter,
                children: [...before, ?current],
              ),
              child: Text(
                text,
                key: ValueKey(text),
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
    super.key,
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

/// The invite before it is opened: a closed envelope with the name of whoever
/// it is for.
class _Letter extends StatelessWidget {
  const _Letter({required this.to});

  final String? to;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 132,
    child: CustomPaint(
      painter: _EnvelopePainter(
        seal: context.colors.contentBrand,
        corners: context.shapes.mediumRadius,
      ),
      child: Align(
        alignment: const Alignment(0, 0.8),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: context.spacing.space3),
          child: Text(
            to == null ? "For you" : "For $to",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall!
                .copyWith(color: _PaperColors.ink),
          ),
        ),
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
