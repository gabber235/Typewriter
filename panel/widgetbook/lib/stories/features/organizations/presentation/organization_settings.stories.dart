import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/network.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/computer_pictures.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Where the founder changes the organization, hands it over and deletes it.
///
/// Everything can be done for real: give it another name or picture and apply
/// that, hand it over to somebody, or delete it and say goodbye. Begin with
/// "Name is taken" and apply any new name to see it refused. "Hand it over
/// elsewhere" is the founder doing so on another device while this page is
/// open, and "Make me the founder" is what the next one sees.
@widgetbook.UseCase(
  name: "Organization page",
  type: OrganizationSettingsPage,
  path: "Organization/Settings",
)
Widget organizationSettingsUseCase(BuildContext context) {
  final begin = context.knobs.object.dropdown(
    label: "Begin with",
    options: _Start.values,
    labelBuilder: (start) => start.label,
  );
  return _SettingsStory(key: ValueKey(begin), begin: begin);
}

enum _Start {
  founder("Founder"),
  member("Not the founder"),
  handingOver("Handing over"),
  handedOver("Handed over"),
  deleting("Deleting"),
  deleted("Deleted"),
  taken("Name is taken"),
  alone("Only member"),
  loading("Loading"),
  notLoaded("Did not load"),
  failing("Nothing works");

  const _Start(this.label);

  final String label;

  bool get opensDialog =>
      this == handingOver || this == deleting || this == deleted;
}

class _SettingsStory extends HookWidget {
  const _SettingsStory({required this.begin, super.key});

  final _Start begin;

  static const _answersAfter = Duration(milliseconds: 900);
  static const _failure = NatsClientException(
    kind: NatsFailureKind.timeout,
    message: "The story service does not answer",
  );

  /// The panel keeps trying after a timeout, and gives up after this.
  static const _refuses = NatsClientException(
    kind: NatsFailureKind.permission,
    message: "The story service refuses to answer",
  );

  @override
  Widget build(BuildContext context) {
    final start = useState(begin);
    final world = useMemoized(() => _World(start.value), [start.value]);
    // Somebody does it on another device while the page is open.
    useEffect(() {
      if (start.value != _Start.handedOver) return null;
      final later = Timer(_answersAfter * 3, () => world.foundedBy(2));
      return later.cancel;
    }, [world]);
    final presses = [
      if (StoryWindow.of(context) == StoryWindow.phone &&
          start.value.opensDialog)
        Press.scrolling<OrganizationLook>(500),
      ...switch (start.value) {
        _Start.handingOver => [Press.on("Hand over")],
        _Start.deleting => [Press.on("Delete")],
        _Start.deleted => [
          Press.on("Delete"),
          Press.typing("night_market"),
          Press.holding<DeleteOrganizationCard>("Delete", HoldWeight.permanent),
        ],
        _ => const <Press>[],
      },
    ];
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
                states: [for (final start in _Start.values) start.label],
                state: start.value.index,
                onChanged: (next) => start.value = _Start.values[next],
                more: [
                  if (start.value == _Start.member)
                    Button(
                      label: "Make me the founder",
                      size: ButtonSize.small,
                      onPressed: () => world.foundedBy(0),
                    )
                  else if (start.value == _Start.founder)
                    Button(
                      label: "Hand it over elsewhere",
                      size: ButtonSize.small,
                      onPressed: () => world.foundedBy(2),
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
                  key: ValueKey(start.value),
                  [
                    signedIn(ada, organization: world.organization),
                    latency(_answersAfter),
                    ownPicturesFrom(
                      ComputerPictures(
                        takes: _answersAfter * 2,
                        fails: start.value == _Start.failing,
                      ),
                    ),
                    membershipOf(world.membership),
                    userService(world.service, services: world.services),
                  ],
                  presses: presses,
                  at: PanelLocation.route(
                    organizationPage(const OrganizationSettingsRoute()),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The backend of one beginning.
final class _World {
  _World(_Start start)
    : members = storyMembers(Generator(7), start == _Start.alone ? 1 : 12) {
    organization = skir.Organization(
      organizationId: acme.organizationId,
      name: "night_market",
      logoUrl: generateOrganizationIconUrl("night market"),
      founderId: members[start == _Start.member ? 2 : 0].userId,
      createdAt: DateTime.utc(2026, 3, 14),
      revision: 1,
    );
    final failure = start == _Start.failing ? _SettingsStory._failure : null;
    membership = FakeMembershipService(
      roles: storyRoles,
      members: start == _Start.loading ? null : members,
      joinCodes: start == _Start.alone ? const [] : [joinCode("friends")],
    );
    service = FakeUserService(
      organizations: [organization],
      membership: membership,
      commandFailure: failure,
      nameTaken: (_) => start == _Start.taken,
      readFailure: start == _Start.notLoaded ? _SettingsStory._refuses : null,
    );
    final runs = start == _Start.alone ? null : smallNetwork();
    services = FakeServicesService(
      services: start == _Start.loading ? null : runs?.services ?? const [],
      topology: runs?.topology,
      topologyArrives: start != _Start.loading,
    );
  }

  final List<skir.OrganizationMember> members;
  late final skir.Organization organization;
  late final FakeMembershipService membership;
  late final FakeUserService service;
  late final FakeServicesService services;

  /// The member at [index] becomes the founder, as if done elsewhere.
  void foundedBy(int index) {
    final now = service.organizations.firstOrNull;
    if (now == null) return;
    service.become(now.foundedBy(members[index].userId));
  }
}
