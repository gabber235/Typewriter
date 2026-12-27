import "package:typewriter_panel/typewriter_panel.dart";

/// Bridges the live moderation projection into route content states.
///
/// Loading and failures stay at the projection boundary. Once data exists,
/// [JoinRequestsList] owns transient selection while this widget remains a
/// provider consumer only.
class JoinRequestsTab extends HookConsumerWidget {
  const JoinRequestsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(visibleOrganizationJoinRequestsProvider);

    return requestsAsync(
      name: "Join Requests",
      shrink: true,
      builder: (requests) => JoinRequestsList(requests: requests),
      loading: const SliverShimmerList(
        label: "join requests",
        row: joinRequestShimmer,
      ),
      error: (title, details) => SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorScreen(
          title: title,
          details: details,
          behind: const ShimmerRows(row: joinRequestShimmer),
        ),
      ),
    );
  }
}

/// What a join request looks like before it is there.
const joinRequestShimmer = ShimmerListRow(
  trailing: [
    ShimmerBox(width: 96, height: 36),
    ShimmerBox(width: 96, height: 36),
  ],
);
