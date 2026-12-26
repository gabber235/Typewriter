import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Summarizes admission policy that affects how a code can be used.
/// Expiration is rendered separately because it changes with time.
class JoinCodeTypeBadges extends StatelessWidget {
  const JoinCodeTypeBadges({required this.code, super.key});

  final skir.JoinCode code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      spacing: 6,
      children: [
        if (code.singleUse)
          TypeBadge(
            icon: Icons.looks_one_rounded,
            label: "Single-use",
            color: theme.colorScheme.tertiary,
            backgroundColor: theme.colorScheme.tertiaryContainer,
          )
        else
          TypeBadge(
            icon: Icons.all_inclusive_rounded,
            label: "Multi-use",
            color: theme.colorScheme.onSurfaceVariant,
            backgroundColor: Surface.colorOf(context),
          ),
        if (code.autoAccept.roleIds.isNotEmpty)
          TypeBadge(
            icon: Icons.flash_on_rounded,
            label: "Auto-accept",
            // Brand text is too close to its own tint on a dark surface.
            color: context.isDarkMode
                ? context.colors.contentInfo
                : context.colors.contentBrand,
            backgroundColor: theme.colorScheme.primaryContainer,
          ),
      ],
    );
  }
}
