import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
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
      loading: const SliverFillRemaining(
        child: Shimmer(
          label: "join requests",
          fades: true,
          child: JoinRequestsSample(),
        ),
      ),
      error: (title, details) => SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorScreen(
          title: title,
          details: details,
          behind: const JoinRequestsSample(),
        ),
      ),
    );
  }
}

/// Made up join requests, for the shapes of [Shimmer] and [Ghost].
class JoinRequestsSample extends StatelessWidget {
  const JoinRequestsSample({super.key});

  @override
  Widget build(BuildContext context) => SampleSliver(
    rowHeight: 72,
    builder: (context, rows) => _SampleRequests(rows: rows),
  );
}

class _SampleRequests extends HookWidget {
  const _SampleRequests({required this.rows});

  final int rows;

  static const _names = [
    "Eleanor Whitfield",
    "Tom Reyes",
    "Priya Raman",
    "Lucas van Dijk",
    "Mia Chen",
    "Oliver Santos",
  ];

  static List<skir.OrganizationJoinRequest> _requests(int rows) {
    final now = clock.now().toUtc();
    return [
      for (var index = 0; index < rows; index++)
        if (_names[index % _names.length] case final name)
          skir.OrganizationJoinRequest(
            requestId: skir.recordId("join_request:sample_$index"),
            userId: skir.recordId("user:sample_$index"),
            userName: name,
            userEmail: "${name.replaceAll(" ", ".")}@example.com".toLowerCase(),
            userAvatarUrl: null,
            requestedAt: now,
            expiresAt: now.add(const Duration(days: 6)),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) =>
      JoinRequestsList(requests: useMemoized(() => _requests(rows), [rows]));
}
