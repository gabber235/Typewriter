import "package:typewriter_panel/typewriter_panel.dart";

/// Adds keyboard commands for the current preview and source result tree.
///
/// Preview commands are exposed while a result is active, and the new order of
/// the results while a source holds one back.
class SearchShortcuts extends ConsumerWidget {
  const SearchShortcuts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    return ManagedActionSet(
      shortcuts: [
        if (controller.currentPreview case final result?)
          searchSelectShortcut(controller, result),
        ...searchListShortcuts(controller),
      ],
      child: child,
    );
  }
}

ActionShortcut searchSelectShortcut(
  SearchController<dynamic> controller,
  SearchResult result,
) => ActionShortcut(
  command: SearchCommands.selectResult,
  label: controller.isSelected(result.id) ? "Deselect" : "Select",
  priority: 0,
  onInvoke: (_) => controller.toggleSelected(result.id),
);

/// The keys of the result list: the new order a source holds back, and a digit
/// for the first nine results of the shown groups, including those in
/// collapsed sections.
List<ActionShortcut> searchListShortcuts(SearchController<dynamic> controller) {
  final results = controller.shownNodes
      .walk()
      .whereType<SearchResultNode>()
      .map((node) => node.result)
      .take(9)
      .toList();
  return [
    if (controller.newOrderNotice != null)
      ActionShortcut(
        command: SearchCommands.showNewOrder,
        label: searchNewOrderLabel,
        priority: 0,
        onInvoke: (_) => controller.showNewOrder(),
      ),
    if (!controller.isBusy)
      ActionShortcut.number(
        command: SearchCommands.openResult,
        priority: 0,
        show: false,
        count: results.length,
        onNumber: (_, index) {
          final result = results[index];
          if (controller.activationState(result) is SearchActivationEnabled) {
            controller.activate(result);
          }
        },
      ),
  ];
}
