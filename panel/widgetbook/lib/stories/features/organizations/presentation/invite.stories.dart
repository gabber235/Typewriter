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
/// Choose what the invite does and accept it. An invite that asks first is
/// answered with "They say yes", also while the page is still open.
@widgetbook.UseCase(
  name: "Invite link",
  type: InvitePage,
  path: "Organization/Organizations",
)
Widget invitePageUseCase(BuildContext context) => _InviteStory(
  begin: context.knobs.object.dropdown(
    label: "The invite",
    options: _Invite.values,
    labelBuilder: (invite) => invite.label,
  ),
  accepted: context.knobs.boolean(label: "Accepted"),
);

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
}

class _InviteStory extends HookWidget {
  _InviteStory({required this.begin, required this.accepted})
    : super(key: ValueKey((begin, accepted)));

  final _Invite begin;
  final bool accepted;

  static const _answersAfter = Duration(milliseconds: 900);

  @override
  Widget build(BuildContext context) {
    final invite = useState(begin);
    final service = useMemoized(() => _serviceFor(invite.value), [
      invite.value,
    ]);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProviderScope(
            child: Container(
              color: context.colors.canvas,
              padding: EdgeInsets.all(context.spacing.space3),
              child: Switchboard(
                states: [for (final invite in _Invite.values) invite.label],
                state: invite.value.index,
                onChanged: (next) => invite.value = _Invite.values[next],
                more: [
                  Button(
                    label: "They say yes",
                    size: ButtonSize.small,
                    onPressed: () {
                      if (service.waiting.firstOrNull case final request?) {
                        service.answer(request, accepted: true);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, place) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: place.biggest),
                child: Story(
                  key: ValueKey(invite.value),
                  [
                    latency(_answersAfter),
                    if (invite.value == _Invite.signedOut)
                      const _SignsInHere()
                    else ...[
                      signedIn(ada),
                      userService(service),
                    ],
                  ],
                  at: PanelLocation.route(InviteRoute(code: "k3y")),
                  presses: [
                    if (accepted && invite.value != _Invite.signedOut)
                      Press.on("Accept the invite"),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static FakeUserService _serviceFor(_Invite invite) => FakeUserService(
    organizations: [if (invite == _Invite.alreadyIn) _team],
    joinRequests: switch (invite) {
      _Invite.alreadyAsked => [_requestFor(_team)],
      _Invite.waitsForTooMany => [
        for (var number = 1; number <= UserJoinRequests.mostPending; number++)
          _requestFor(organization("Guild $number")),
      ],
      _ => const [],
    },
    invited: invite == _Invite.gone ? null : (_) => _team,
    letsIn: (_) => invite == _Invite.letsIn,
  );

  static skir.Organization get _team => organizationToShow(
    organizationId: skir.recordId("organization:night_market"),
    name: "night_market",
    logoUrl: generateOrganizationIconUrl("night market"),
  );

  static skir.UserJoinRequest _requestFor(skir.Organization asked) =>
      skir.UserJoinRequest(
        requestId: skir.recordId("request_to_join:${asked.name}"),
        organizationId: asked.organizationId,
        organizationName: asked.name,
        organizationLogoUrl: asked.logoUrl,
        requestedAt: clock.now().subtract(const Duration(days: 1)),
        expiresAt: clock.now().add(const Duration(days: 6)),
      );
}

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
