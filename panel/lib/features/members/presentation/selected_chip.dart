import "package:typewriter_panel/typewriter_panel.dart";

/// Compact summary and clear action for the current member selection.
///
/// It reflects transient selection owned by the surrounding list and never
/// mutates membership data. Clearing delegates to the list coordinator so
/// table and tablet layouts retain identical selection semantics.
class SelectedChip extends StatelessWidget {
  const SelectedChip({
    required this.selectedCount,
    required this.onClearSelection,
    super.key,
  });

  final int selectedCount;
  final VoidCallback onClearSelection;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: "Unselect all",
      child: Button(
        label: "$selectedCount selected",
        size: ButtonSize.small,
        strength: ButtonStrength.soft,
        color: context.colors.brand,
        trailing: const Icon(Icons.close_rounded),
        onPressed: onClearSelection,
      ),
    );
  }
}
