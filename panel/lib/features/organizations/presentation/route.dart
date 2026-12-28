import "dart:ui" as ui;

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "choices.dart";
part "create_organization.dart";
part "first_day.dart";
part "join_organization.dart";
part "organization_card.dart";
part "organizations.dart";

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

    final content = _Dotted(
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

    if (context.isSmallerThanOrEqualTo(.tablet)) {
      return SimpleScaffold(
        appBar: AppBar(
          toolbarHeight: 56,
          automaticallyImplyLeading: false,
          title: const SizedBox.shrink(),
          actions: [
            const UnsavedWorkButton(),
            const HelpMenu(),
            const UserMenu(compact: true),
            SizedBox(width: context.spacing.space2),
          ],
        ),
        child: content,
      );
    }

    return Stack(
      children: [
        content,
        const Positioned(
          top: 8,
          right: 8,
          child: NoticesBelow(child: UnsavedWorkButton()),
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

/// The page once it knows where a person belongs. On their first day that is
/// nowhere yet.
class _YourOrganizations extends HookConsumerWidget {
  const _YourOrganizations({
    required this.organizations,
    required this.joinRequests,
  });

  final List<skir.Organization> organizations;
  final List<skir.UserJoinRequest> joinRequests;

  /// A new card is seen to land before it opens.
  static const _landing = Duration(milliseconds: 900);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = _usePlaces(organizations, joinRequests);
    final creating = _usePopup();
    final joining = _usePopup();
    useListenable(Listenable.merge([creating, joining]));
    final cardOpen =
        creating.presentation != PopupPresentation.closed ||
        joining.presentation != PopupPresentation.closed;
    final typing = ref.watch(activeCommandModeProvider) == CommandMode.typing;
    final joined = [
      for (final place in places)
        if (place case JoinedPlace(:final organization)) organization,
    ];

    void open(skir.RecordId organization) => context.pushRoute(
      OrganizationRoute(organizationId: organization.id),
      onFailure: (error) =>
          debugPrint("Failed to navigate to organization route: $error"),
    );

    Future<void> land(skir.RecordId organization) async {
      final route = ModalRoute.of(context);
      creating.close();
      if (!MediaQuery.disableAnimationsOf(context)) {
        await Future<void>.delayed(_landing);
      }
      // They may have gone somewhere else already.
      if (context.mounted && (route?.isCurrent ?? true)) open(organization);
    }

    final create = _Choice(creating, _CreateCard(onCreated: land));
    final join = _Choice(
      joining,
      _JoinCard(
        waiting: joinRequests.where((request) => !request.isExpired).length,
        onAsked: joining.close,
      ),
    );
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.create,
          label: "New organization",
          priority: 1,
          onInvoke: (_) => creating.openFocused(),
        ),
        if (joined.isNotEmpty && !typing && !cardOpen)
          ActionShortcut.number(
            command: NavigationCommands.openOrganization,
            priority: 1,
            count: min(9, joined.length),
            onNumber: (_, index) => open(joined[index].organizationId),
          ),
      ],
      child: StateSwitch(
        content: places.isEmpty
            ? null
            : _OrganizationDesk(
                places: places,
                onOpen: (organization) => open(organization.organizationId),
                create: create,
                join: join,
              ),
        cover: places.isNotEmpty ? null : _FirstDay(create: create, join: join),
      ),
    );
  }
}

AnchoredPopupController _usePopup() {
  final popup = useMemoized(AnchoredPopupController.new);
  useEffect(() => popup.dispose, [popup]);
  return popup;
}

class _EntryLoading extends StatelessWidget {
  const _EntryLoading();

  static final _places = [
    for (final (index, name) in const [
      "Riverside",
      "Night market",
      "The old harbor",
    ].indexed)
      OrganizationPlace.joined(
        skir.Organization(
          organizationId: skir.recordId("organization:sample_$index"),
          name: name,
          logoUrl: "",
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) => Shimmer(
    label: "organizations",
    child: _OrganizationDesk(places: _places, onOpen: (_) {}),
  );
}
