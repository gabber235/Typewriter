import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Coordinates the live member projection with shared selection state.
///
/// Selection is local UI state and is intersected with the last rendered member
/// ids. Bulk removal captures that intersection and submits
/// each repository command through shared local work. Failures leave later
/// members eligible for removal; successful ids are cleared from selection.
/// This widget also chooses the table or tablet list and projection error UI.
class MembersTab extends HookConsumerWidget {
  const MembersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final membersAsync = ref.watch(organizationMembersProvider);
    final selectedIds = useState<Set<skir.RecordId>>({});
    final liveMembers = useRef<List<skir.OrganizationMember>>([]);
    final removing = useButtonController();

    useEffect(() {
      final memberIds = liveMembers.value
          .map((member) => member.userId)
          .toSet();
      final validSelection = selectedIds.value.intersection(memberIds);
      if (validSelection.length == selectedIds.value.length) return null;
      selectedIds.value = validSelection;
      return null;
    }, [liveMembers.value, selectedIds.value]);

    Future<void> removeSelection() async {
      final memberIds = liveMembers.value
          .map((member) => member.userId)
          .toSet();
      final idsToRemove = selectedIds.value.intersection(memberIds);
      if (idsToRemove.isEmpty) {
        selectedIds.value = {};
        return;
      }

      final succeeded = <skir.RecordId>{};
      String? refused;
      for (final id in idsToRemove) {
        try {
          await ref.executeMembership(
            ref.membershipCommands.remove(id),
            (response) => response.requireAccepted(),
          );
          succeeded.add(id);
        } on ApiException catch (error) {
          refused ??= error.message;
        } on SubmissionException {
          continue;
        }
      }
      if (context.mounted) {
        selectedIds.value = selectedIds.value.difference(succeeded);
      }
      if (refused != null) throw ToldFailure(refused);
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsetsGeometry.symmetric(vertical: 12),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Text(
                  "Current Members",
                  style: theme.textTheme.titleMedium,
                ),
              ),
              PinnedHeaderSliver(
                child: AnimatedSize(
                  duration: 800.ms,
                  alignment: .topLeft,
                  curve: ElasticOutCurve(0.9),
                  child: AnimatedSwitcher(
                    duration: 400.ms,
                    child: selectedIds.value.isEmpty
                        ? const SizedBox.shrink()
                        : BulkMemberActions(
                            selectedCount: selectedIds.value.length,
                            selectedIds: selectedIds.value,
                            removing: removing,
                            onRemove: removeSelection,
                            onUnselect: (ids) => selectedIds.value = selectedIds
                                .value
                                .difference(ids),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        membersAsync(
          name: "Members",
          builder: (members) {
            liveMembers.value = members;
            return SliverStaggerScope(
              sliver: context.isDesktop
                  ? MembersTable(
                      members: members,
                      selectedIds: selectedIds,
                      onRemoveSelection: removing.press,
                    )
                  : MembersTabletList(
                      members: members,
                      selectedIds: selectedIds,
                      onRemoveSelection: removing.press,
                    ),
            );
          },
          loading: const SliverFillRemaining(
            child: Shimmer(
              label: "members",
              fades: true,
              child: MembersSample(),
            ),
          ),
          error: (title, details) => SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorScreen(
              title: title,
              details: details,
              behind: const MembersSample(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Made up members, for the shapes of [Shimmer] and [Ghost].
class MembersSample extends HookWidget {
  const MembersSample({super.key});

  static const _people = [
    ("Eleanor Whitfield", ["Admin", "Editor"]),
    ("Tom Reyes", ["Writer"]),
    ("Priya Raman", ["Editor", "Moderator"]),
    ("Lucas van Dijk", ["Writer"]),
    ("Mia Chen", ["Guest"]),
    ("Oliver Santos", ["Writer", "Moderator"]),
    ("Hana Sato", ["Guest"]),
    ("Benjamin Clarke", ["Editor"]),
  ];

  static List<skir.OrganizationMember> _members(int rows) => [
    for (var index = 0; index < rows; index++)
      if (_people[index % _people.length] case (final name, final roles))
        skir.OrganizationMember(
          userId: skir.recordId("user:sample_$index"),
          name: name,
          email: "${name.replaceAll(" ", ".")}@example.com".toLowerCase(),
          avatarUrl: null,
          roles: [for (final role in roles) sampleRole(role)],
          joinedAt: DateTime.utc(2026),
        ),
  ];

  @override
  Widget build(BuildContext context) {
    final selectedIds = useState<Set<skir.RecordId>>({});
    return SampleSliver(
      rowHeight: 56,
      builder: (context, rows) => context.isDesktop
          ? MembersTable(
              members: _members(rows),
              selectedIds: selectedIds,
              onRemoveSelection: () {},
            )
          : MembersTabletList(
              members: _members(rows),
              selectedIds: selectedIds,
              onRemoveSelection: () {},
            ),
    );
  }
}

/// A made up role, for the shapes of [Shimmer] and [Ghost].
skir.OrganizationRole sampleRole(String name) => skir.OrganizationRole(
  roleId: skir.recordId("organization_role:sample_${name.toLowerCase()}"),
  name: name,
  color: skir.Color.defaultInstance,
  defaultRole: false,
  assignable: true,
  deletable: false,
);
