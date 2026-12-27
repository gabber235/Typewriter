import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Touch oriented member projection with one expandable card per member.
///
/// It shares selection semantics with [MembersTable], but delegates row detail
/// and role editing to [MemberTabletCard]. Animated removal temporarily ignores
/// pointer input; this wrapper does not separately exclude keyboard focus.
class MembersTabletList extends HookConsumerWidget {
  const MembersTabletList({
    required this.members,
    required this.selectedIds,
    required this.onRemoveSelection,
    super.key,
  });

  final List<skir.OrganizationMember> members;
  final ValueNotifier<Set<skir.RecordId>> selectedIds;
  final Future<void> Function() onRemoveSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final animation = useSliverAnimatedList(
      items: members,
      identity: (item) => item.userId,
      removedItemBuilder: (context, item, animation) =>
          _child(context, item, selectedIds, animation, ignorePointer: true),
    );

    if (members.isEmpty) {
      return SliverFillRemaining(
        child: const EmptyState(
          icon: MaterialSymbols.groups_2_rounded,
          title: "No members yet",
          description: "Invite someone to get started!",
        ),
      );
    }

    final allSelected =
        members.isNotEmpty && selectedIds.value.length == members.length;
    final someSelected =
        selectedIds.value.isNotEmpty &&
        selectedIds.value.length < members.length;

    void handleSelectAll() {
      if (allSelected || someSelected) {
        selectedIds.value = {};
      } else {
        selectedIds.value = members.map((m) => m.userId).toSet();
      }
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: StaggerEntrance(
            child: GestureDetector(
              onTap: handleSelectAll,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: context.spacing.space2),
                decoration: BoxDecoration(
                  color: Surface.colorOf(context),
                  borderRadius: BorderRadius.vertical(
                    top: context.shapes.mediumRadius,
                  ),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: allSelected,
                      mixed: someSelected && !allSelected,
                      semanticLabel: "Select all",
                      onChanged: (_) => handleSelectAll(),
                    ),
                    Text(
                      "Select all",
                      style: Theme.of(context).textTheme.bodyMedium!
                          .copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        SliverAnimatedRows(
          key: animation.key,
          initialItemCount: animation.items.length,
          itemBuilder: (context, index, animation) {
            final member = members[index];
            return _child(context, member, selectedIds, animation);
          },
        ),
      ],
    );
  }

  Widget _child(
    BuildContext context,
    skir.OrganizationMember member,
    ValueNotifier<Set<skir.RecordId>> selectedIds,
    Animation<double> animation, {
    bool ignorePointer = false,
  }) {
    return IgnorePointer(
      key: ValueKey(member.userId),
      ignoring: ignorePointer,
      child: ElasticTransition(
        animation: animation,
        child: StaggerEntrance(
          child: Padding(
            padding: EdgeInsets.only(bottom: context.spacing.space3),
            child: MemberTabletCard(
              key: ValueKey(member.userId),
              member: member,
              isSelected: selectedIds.value.contains(member.userId),
              onSelectionChanged: (selected) {
                if (selected) {
                  selectedIds.value = {...selectedIds.value, member.userId};
                } else {
                  selectedIds.value = selectedIds.value
                      .where((id) => id != member.userId)
                      .toSet();
                }
              },
              onSelectAll: () => selectedIds.value = members
                  .map((member) => member.userId)
                  .toSet(),
              onClearSelection: () => selectedIds.value = {},
              hasSelection: selectedIds.value.isNotEmpty,
              onRemoveSelection: onRemoveSelection,
            ),
          ),
        ),
      ),
    );
  }
}
