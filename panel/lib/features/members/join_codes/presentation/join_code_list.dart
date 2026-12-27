import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Mobile presentation of the active join code projection.
///
/// Selection is shared with the route so bulk actions behave identically on
/// mobile and desktop. Animated removal is visual only. Revocation and expiry
/// visibility comes from the shared activity and local expiry projections.
class JoinCodesCardList extends HookConsumerWidget {
  const JoinCodesCardList({
    required this.codes,
    required this.selectedCodes,
    required this.onRevokeSelection,
    super.key,
  });

  final List<skir.JoinCode> codes;
  final ValueNotifier<Set<skir.RecordId>> selectedCodes;
  final Future<void> Function() onRevokeSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final animated = useSliverAnimatedList(
      items: codes,
      identity: (code) => code.code,
      removedItemBuilder: (context, code, animation) =>
          _child(context, code, animation, deleting: true),
    );

    if (codes.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: MaterialSymbols.link_off_rounded,
          title: "No active join codes",
          description: "Generate a join code above to get started!",
        ),
      );
    }

    final allSelected = selectedCodes.value.length == codes.length;
    final someSelected = selectedCodes.value.isNotEmpty && !allSelected;

    void handleSelectAll() {
      selectedCodes.value = allSelected || someSelected
          ? {}
          : codes.map((code) => code.code).toSet();
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverFloatingHeader(
          child: Container(
            color: Surface.colorOf(context),
            padding: EdgeInsets.symmetric(vertical: context.spacing.space2),
            child: StaggerEntrance(
              child: GestureDetector(
                onTap: handleSelectAll,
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
          key: animated.key,
          initialItemCount: animated.items.length,
          itemBuilder: (context, index, animation) =>
              _child(context, animated.items[index], animation),
        ),
      ],
    );
  }

  Widget _child(
    BuildContext context,
    skir.JoinCode code,
    Animation<double> animation, {
    bool deleting = false,
  }) => ExcludeInteraction(
    key: ValueKey(code.code),
    excluding: deleting,
    child: ElasticTransition(
      animation: animation,
      child: StaggerEntrance(
        child: Padding(
          padding: EdgeInsets.only(bottom: context.spacing.space2),
          child: JoinCodeCard(
            code: code,
            isSelected: selectedCodes.value.contains(code.code),
            onSelectionChanged: (selected) {
              selectedCodes.value = selected
                  ? {...selectedCodes.value, code.code}
                  : selectedCodes.value
                        .where((item) => item != code.code)
                        .toSet();
            },
            onSelectAll: () =>
                selectedCodes.value = codes.map((code) => code.code).toSet(),
            onClearSelection: () => selectedCodes.value = {},
            hasSelection: selectedCodes.value.isNotEmpty,
            onRevokeSelection: onRevokeSelection,
          ),
        ),
      ),
    ),
  );
}
