import "package:typewriter_panel/typewriter_panel.dart";

part "primary_search.g.dart";

/// What primary search looks through on the current route.
///
/// It is composed again for each opening, so it always fits the route. With an
/// [aim] it opens on what can be created for it.
@riverpod
PaletteRequest<void> primarySearchRequest(Ref ref, {CreationAim? aim}) =>
    buildPrimarySearchRequest(ref, aim: aim);

/// Compact app bar trigger for primary search.
class PrimarySearchButton extends StatelessWidget {
  const PrimarySearchButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AppBarControl(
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
      fill: context.isDarkMode
          ? context.colors.surfaceContainer
          : context.colors.surface,
      color: context.colors.contentSecondary,
    );
  }
}
