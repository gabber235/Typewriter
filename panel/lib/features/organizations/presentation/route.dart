import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "create_organization.dart";
part "join_organization.dart";
part "organizations.dart";

/// Entry route for selecting an organization, joining one, or creating one.
///
/// This page waits on the user scoped organization and join request projections,
/// then composes their ready values into the three entry actions. It does not
/// mutate either projection directly; child forms call their provider owners.
@RoutePage()
class IndexPage extends ConsumerWidget {
  const IndexPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizations = ref.watch(organizationsProvider);
    final joinRequests = ref.watch(userJoinRequestsProvider);

    final content = Center(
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
            child: _IndexPageContent(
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
            const MutationActivityButton(),
            const FooterSidebarLinks(compact: true, expand: false),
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
          child: NoticesBelow(child: MutationActivityButton()),
        ),
        const Positioned(
          left: 8,
          bottom: 8,
          child: Pane(
            id: "footer",
            highlightOnFocus: false,
            trapFocus: false,
            child: FooterSidebarLinks(expand: false),
          ),
        ),
      ],
    );
  }
}

/// Layout for the organization entry actions once their projections are ready.
///
/// The list, join form, and create form share one scroll surface so loading and
/// error handling stay at the provider boundary above this widget.
class _IndexPageContent extends StatelessWidget {
  const _IndexPageContent({
    required this.organizations,
    required this.joinRequests,
  });

  final List<skir.Organization> organizations;
  final List<skir.UserJoinRequest> joinRequests;

  Widget spacer(BuildContext context) => SliverGap(context.spacing.space6);

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverStaggerScope(
            sliver: CenteredSliverMainAxisGroup(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space4,
                    vertical: context.spacing.space6,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      if (organizations.isNotEmpty) ...[
                        _OrganizationsSelector(organizations: organizations),
                        spacer(context),
                        const SliverStaggerEntrance(
                          sliver: SliverToBoxAdapter(child: LabeledDivider()),
                        ),
                        spacer(context),
                      ],
                      _JoinOrganization(joinRequests: joinRequests),
                      spacer(context),
                      const SliverStaggerEntrance(
                        sliver: SliverToBoxAdapter(child: LabeledDivider()),
                      ),
                      spacer(context),
                      const _CreateOrganization(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryLoading extends StatelessWidget {
  const _EntryLoading();

  @override
  Widget build(BuildContext context) => Semantics(
    label: "Loading organizations",
    container: true,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space4,
        children: [
          ShimmerBox.line(
            width: 240,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const ShimmerBox(height: 44),
          const ShimmerRows(row: ShimmerListRow(), count: 4),
        ],
      ),
    ),
  );
}
