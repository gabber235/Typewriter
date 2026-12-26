import "package:typewriter_panel/typewriter_panel.dart";

part "primary_search.g.dart";

/// What primary search looks through on the current route.
///
/// It is composed again for each opening, so it always fits the route.
@riverpod
PaletteRequest<void> primarySearchRequest(Ref ref) =>
    buildPrimarySearchRequest(ref);

/// Compact app bar trigger for primary search.
class PrimarySearchButton extends StatelessWidget {
  const PrimarySearchButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colorScheme;
    return AppBarControl.filled(
      contentBuilder: (context, compact) => AppBarControlContent(
        compact: compact,
        icon: const Icon(Icons.search_rounded, size: 18),
        label: "Search",
        shortcut: const CommandKeysDisplay(GeneralCommands.search),
      ),
      tooltip: "Search",
      semanticLabel: "Search",
      preferredWidth: 360,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        alignment: Alignment.centerLeft,
        minimumSize: const Size.fromHeight(40),
        backgroundColor: colors.surfaceContainer,
        foregroundColor: colors.onSurfaceVariant,
      ),
    );
  }
}
