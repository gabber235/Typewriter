import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The page behind an invite link somebody sent.
///
/// Accept the invite and see what comes of it. The buttons below open another
/// link on the same page, each with its own end, and pressing one again begins it
/// anew. Once you accepted "Asks first" or "Already asked", "They say yes"
/// answers while the page is still open. "Answers in" is how long the
/// server takes.
@widgetbook.UseCase(
  name: "Invite link",
  type: InvitePage,
  path: "Organization/Organizations",
)
Widget invitePageUseCase(BuildContext context) {
  final invite = context.knobs.object.dropdown(
    label: "The invite",
    options: _Invite.values,
    labelBuilder: (invite) => invite.label,
  );
  final answers = context.knobs.object.dropdown(
    label: "Answers in",
    options: _Answers.values,
    initialOption: _Answers.usual,
    labelBuilder: (answers) => answers.label,
  );
  final accepted = context.knobs.boolean(label: "Accepted");
  final service = _serviceFor(invite);
  return Story(
    [
      latency(answers.takes),
      if (invite == _Invite.signedOut)
        const _SignsInHere()
      else ...[
        signedIn(ada),
        userService(service),
      ],
    ],
    at: PanelLocation.route(InviteRoute(code: invite.name)),
    presses: [
      if (accepted && invite != _Invite.signedOut)
        Press.on("Accept the invite"),
    ],
    states: invite == _Invite.signedOut ? null : _links(service),
  );
}

enum _Answers {
  atOnce("At once", Duration.zero),
  usual("Under a second", Duration(milliseconds: 700)),
  slowly("Three seconds", Duration(seconds: 3));

  const _Answers(this.label, this.takes);

  final String label;
  final Duration takes;
}

enum _Invite {
  asksFirst("Asks first"),
  letsIn("Lets in at once"),
  gone("Expired"),
  alreadyIn("Already a member"),
  alreadyAsked("Already asked"),
  waitsForTooMany("Waits for five"),
  signedOut("Not signed in");

  const _Invite(this.label);

  final String label;

  /// A link that is opened again has a number behind its name.
  static _Invite of(String code) => values.byName(code.split("-").first);
}

/// Every link somebody who is signed in can open, and the yes of the team.
WorldStates _links(FakeUserService service) {
  final links = [
    for (final invite in _Invite.values)
      if (invite != _Invite.signedOut) invite,
  ];
  return WorldStates(
    names: [for (final link in links) link.label, "They say yes"],
    current: (ref) {
      final code = ref.watch(routeParamProvider("code"));
      return code == null ? 0 : max(0, links.indexOf(_Invite.of(code)));
    },
    go: (world, state) {
      if (state == links.length) {
        final request = service.waiting.firstOrNull;
        if (request != null) return service.answer(request, accepted: true);
        // Nobody asked yet, so this goes back to where a person can.
        return unawaited(_open(_Invite.asksFirst, world, service));
      }
      unawaited(_open(links[state], world, service));
    },
  );
}

/// How many links were opened, so the same one again is a new letter.
var _opened = 0;

/// The page goes first. A membership that ends has the router look at its pages
/// again, and that takes back a page that is only just opening.
Future<void> _open(_Invite link, World world, FakeUserService service) async {
  _opened++;
  unawaited(
    world.container
        .read(appRouterProvider)
        .navigate(InviteRoute(code: "${link.name}-$_opened")),
  );
  await WidgetsBinding.instance.endOfFrame;
  service.move(
    organizations: _organizationsOf(link),
    joinRequests: _requestsOf(link),
  );
}

FakeUserService _serviceFor(_Invite invite) => FakeUserService(
  organizations: _organizationsOf(invite),
  joinRequests: _requestsOf(invite),
  invited: (code) => _Invite.of(code) == _Invite.gone ? null : _team,
  letsIn: (code) => _Invite.of(code) == _Invite.letsIn,
);

List<skir.Organization> _organizationsOf(_Invite invite) => [
  if (invite == _Invite.alreadyIn) _team,
];

List<skir.UserJoinRequest> _requestsOf(_Invite invite) => switch (invite) {
  _Invite.alreadyAsked => [_requestFor(_team)],
  _Invite.waitsForTooMany => [
    for (var number = 1; number <= UserJoinRequests.mostPending; number++)
      _requestFor(organization("Guild $number")),
  ],
  _ => const [],
};

skir.Organization get _team => organizationToShow(
  organizationId: skir.recordId("organization:night_market"),
  name: "night_market",
  logoUrl: generateOrganizationIconUrl("night market"),
);

skir.UserJoinRequest _requestFor(skir.Organization asked) =>
    skir.UserJoinRequest(
      requestId: skir.recordId("request_to_join:${asked.name}"),
      organizationId: asked.organizationId,
      organizationName: asked.name,
      organizationLogoUrl: asked.logoUrl,
      requestedAt: clock.now().subtract(const Duration(days: 1)),
      expiresAt: clock.now().add(const Duration(days: 6)),
    );

/// Nobody is signed in, and the browser takes a moment to do that.
final class _SignsInHere extends Trait {
  const _SignsInHere();

  @override
  Slot get slot => Slot.session;

  @override
  String get description => "somebody who still has to sign in";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (world) =>
        world.session.onSignIn = () =>
            Future<void>.delayed(const Duration(seconds: 3)),
  );
}
