import "dart:ui" as ui;

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "choices.dart";
part "create_organization.dart";
part "creation_access.dart";
part "home.dart";
part "invite.dart";
part "join_organization.dart";
part "organization_card.dart";
part "organization_look.dart";
part "organizations.dart";
part "paper_colors.dart";

/// Where a person lands after signing in: their organizations, and the way into
/// another one.
///
/// This page waits on the user scoped organization and join request projections.
/// It does not change either of them itself; the cards call their owners.
@RoutePage()
class IndexPage extends ConsumerWidget {
  const IndexPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizations = ref.watch(organizationsProvider);
    final joinRequests = ref.watch(userJoinRequestsProvider);

    return _EntryScaffold(
      child: organizations(
        name: "organizations",
        loading: const _EntryLoading(),
        builder: (organizations) => joinRequests(
          name: "joinRequests",
          loading: const _EntryLoading(),
          builder: (joinRequests) => Pane(
            id: "index",
            primary: true,
            highlightOnFocus: false,
            trapFocus: false,
            child: _YourOrganizations(
              organizations: organizations,
              joinRequests: joinRequests,
            ),
          ),
        ),
      ),
    );
  }
}

/// The page around what a person sees before they are in an organization.
class _EntryScaffold extends HookConsumerWidget {
  const _EntryScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      authSessionProvider.select((session) => session.value != null),
    );
    // What is on the page goes on where it was when a person signs in.
    final content = _Dotted(
      key: useGlobalKey(debugLabel: "Entry page"),
      child: SizedBox.expand(child: child),
    );
    if (!signedIn) return content;
    final controls = ref.watch(windowBarProvider);
    final right = controls?.rightRoom ?? 0;
    if (context.isSmallerThanOrEqualTo(.tablet)) {
      return SimpleScaffold(
        appBar: AppBar(
          toolbarHeight: controls == null ? 56 : WindowBar.height,
          automaticallyImplyLeading: false,
          title: const SizedBox.shrink(),
          actions: [
            const UnsavedWorkButton(),
            const HelpMenu(),
            const UserMenu(compact: true),
            SizedBox(width: right + context.spacing.space2),
          ],
        ),
        child: content,
      );
    }

    return Stack(
      children: [
        content,
        Positioned(
          top: 8,
          right: right + 8,
          child: const NoticesBelow(child: UnsavedWorkButton()),
        ),
        const Positioned(
          left: 8,
          bottom: 8,
          child: Pane(
            id: "footer",
            highlightOnFocus: false,
            trapFocus: false,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [UserMenu(compact: true), HelpMenu()],
            ),
          ),
        ),
      ],
    );
  }
}

/// The page once it knows where a person belongs: a [_Home] with room for
/// everything while that is in a few places or none yet, and a compact
/// [_OrganizationDesk] with many.
class _YourOrganizations extends HookConsumerWidget {
  const _YourOrganizations({
    required this.organizations,
    required this.joinRequests,
  });

  final List<skir.Organization> organizations;
  final List<skir.UserJoinRequest> joinRequests;

  /// A new card is seen to land before it opens.
  static const _landing = Duration(milliseconds: 900);

  /// The most a [_Home] has room for.
  static const _few = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = _usePlaces(organizations, joinRequests);
    final few = places.length <= _few;
    final mayCreate = ref.watch(mayCreateOrganizationsProvider);
    // Asked before the form opens, so nothing in there changes place.
    ref.listen(storesOwnPicturesProvider, (_, _) {});
    final making = useState(false);
    final creating = _usePopup();
    final joining = _usePopup();
    useListenable(Listenable.merge([creating, joining]));
    final cardOpen =
        making.value ||
        creating.presentation != PopupPresentation.closed ||
        joining.presentation != PopupPresentation.closed;
    final typing = ref.watch(activeCommandModeProvider) == CommandMode.typing;
    final joined = [
      for (final place in places)
        if (place case JoinedPlace(:final organization)) organization,
    ];

    // It waits until a person is done with what they do. Once it shows it stays
    // until they go on.
    final celebrates = useRef(false);
    final unlocked = ref.watch(creationUnlockedProvider);
    celebrates.value = unlocked && (celebrates.value || (!typing && !cardOpen));

    void create() => few ? making.value = true : creating.openFocused();
    void celebrated({required bool creates}) {
      ref.read(creationUnlockedProvider.notifier).told();
      if (creates) create();
    }

    void open(skir.RecordId organization) => context.pushRoute(
      OrganizationRoute(organizationId: organization.id),
      onFailure: (error) =>
          debugPrint("Failed to navigate to organization route: $error"),
    );

    Future<void> land(skir.RecordId organization) async {
      final route = ModalRoute.of(context);
      creating.close();
      making.value = false;
      if (!MediaQuery.disableAnimationsOf(context)) {
        await Future<void>.delayed(_landing);
      }
      // They may have gone somewhere else already.
      if (context.mounted && (route?.isCurrent ?? true)) open(organization);
    }

    final waiting = joinRequests.where((request) => !request.isExpired).length;
    return ManagedActionSet(
      shortcuts: [
        if (!celebrates.value && !making.value && (mayCreate || !few))
          ActionShortcut(
            command: ItemCommands.create,
            label: "New organization",
            priority: 1,
            onInvoke: (_) => create(),
          ),
        if (joined.isNotEmpty && !typing && !cardOpen && !celebrates.value)
          ActionShortcut.number(
            command: NavigationCommands.openOrganization,
            priority: 1,
            count: min(9, joined.length),
            onNumber: (_, index) => open(joined[index].organizationId),
          ),
      ],
      child: StateSwitch(
        content: few
            ? _Home(
                places: places,
                onOpen: (organization) => open(organization.organizationId),
                creating: making,
                mayCreate: mayCreate,
                waiting: waiting,
                onCreated: land,
              )
            : _OrganizationDesk(
                places: places,
                onOpen: (organization) => open(organization.organizationId),
                create: _Choice(
                  creating,
                  mayCreate
                      ? _CreateCard(onCreated: land)
                      : const _CreatingNotOpen(),
                  locked: !mayCreate,
                ),
                join: _Choice(
                  joining,
                  _JoinCard(waiting: waiting, onUsed: joining.close),
                ),
              ),
        cover: celebrates.value
            ? _Unlocked(
                onCreate: () => celebrated(creates: true),
                onLater: () => celebrated(creates: false),
              )
            : null,
      ),
    );
  }
}

AnchoredPopupController _usePopup() {
  final popup = useMemoized(AnchoredPopupController.new);
  useEffect(() => popup.dispose, [popup]);
  return popup;
}

/// The page in its shapes, with the typewriter at work beside them.
class _EntryLoading extends StatelessWidget
    implements WaitingCover, ArrivesInParts {
  const _EntryLoading();

  static final _places = [
    for (final (index, name) in const [
      "Riverside",
      "Night market",
      "The old harbor",
    ].indexed)
      OrganizationPlace.joined(
        organizationToShow(
          organizationId: skir.recordId("organization:sample_$index"),
          name: name,
          logoUrl: "",
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) => _Beside(
    host: const _Host(
      doing: TypewriterAct.loading,
      says: Arriving(child: _Waits("Finding your organizations")),
    ),
    child: CoverShapes(
      child: Shimmer(
        label: "organizations",
        child: _HomeList(
          places: _places,
          onOpen: (_) {},
          waiting: 0,
          onCreate: () {},
        ),
      ),
    ),
  );
}

/// Types what a person waits for, in the style around it.
class _Waits extends StatelessWidget {
  const _Waits(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      TypedText(text, style: DefaultTextStyle.of(context).style);
}
