import "package:typewriter_panel/typewriter_panel.dart";

/// Adds keyboard commands for the current preview and source result tree.
///
/// Preview commands are exposed while a result is active, and the new order of
/// the results while a source holds one back. Control plus digit
/// shortcuts activate the first nine results of the shown groups, including
/// descendants of collapsed sections.
class SearchShortcuts extends HookConsumerWidget {
  const SearchShortcuts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final currentPreview = controller.currentPreview;

    final results = controller.shownNodes
        .walk()
        .whereType<SearchResultNode>()
        .map((node) => node.result)
        .take(9)
        .toList();

    return ManagedActionSet(
      shortcuts: [
        if (currentPreview != null)
          ActionShortcut(
            command: FieldCommands.selectResult,
            label: controller.isSelected(currentPreview.id)
                ? "Deselect"
                : "Select",
            priority: 0,
            onInvoke: (_) => controller.toggleSelected(currentPreview.id),
          ),
        if (controller.newOrderNotice != null)
          ActionShortcut(
            command: FieldCommands.showNewOrder,
            label: searchNewOrderLabel,
            priority: 0,
            onInvoke: (_) => controller.showNewOrder(),
          ),
        if (!controller.isBusy)
          ActionShortcut.number(
            command: FieldCommands.openResult,
            priority: 0,
            show: false,
            count: min(results.length, 9),
            onNumber: (_, index) {
              final result = results[index];
              if (controller.activationState(result)
                  is SearchActivationEnabled) {
                controller.activate(result);
              }
            },
          ),
      ],
      child: child,
    );
  }
}
