import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

class OrganizationSearchResultItem extends StatelessWidget {
  const OrganizationSearchResultItem({
    required this.name,
    required this.logoUrl,
    this.selected = false,
    this.focused = false,
    this.loading = false,
    this.onTap,
    this.shortcutActivator,
    super.key,
  });

  factory OrganizationSearchResultItem.organization({
    required skir.Organization organization,
    bool selected = false,
    bool focused = false,
    bool loading = false,
    VoidCallback? onTap,
    ShortcutActivator? shortcutActivator,
    Key? key,
  }) {
    return OrganizationSearchResultItem(
      name: organization.name.formatted,
      logoUrl: organization.logoUrl,
      selected: selected,
      focused: focused,
      loading: loading,
      onTap: onTap,
      shortcutActivator: shortcutActivator,
      key: key,
    );
  }

  final String name;
  final String logoUrl;
  final bool selected;
  final bool focused;
  final bool loading;

  final VoidCallback? onTap;

  final ShortcutActivator? shortcutActivator;

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colorScheme.onSecondaryContainer;
    return SearchResultCard(
      color: color,
      density: SearchResultDensity.row,
      prefix: SearchResultIconTile(
        icon: OrganizationLogo(
          logoUrl: logoUrl,
          size: SearchResultDensity.row.tileSize,
          borderRadius: SearchResultDensity.row.tileRadius,
        ),
        loading: loading,
      ),
      selected: selected,
      focused: focused,
      onTap: onTap,
      content: SearchResultSummary(
        name: SearchResultTitle(title: name),
        kindLabel: "organization",
      ),
      suffix: switch (shortcutActivator) {
        null => null,
        final activator => SearchResultShortcut(activator: activator),
      },
    );
  }
}

class CreateOrganizationSearchResultItem extends StatelessWidget {
  const CreateOrganizationSearchResultItem({
    this.selected = false,
    this.focused = false,
    this.loading = false,
    this.onTap,
    this.shortcutActivator,
    super.key,
  });

  final bool selected;
  final bool focused;
  final bool loading;

  final VoidCallback? onTap;

  final ShortcutActivator? shortcutActivator;

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colorScheme.onSecondaryContainer;
    return SearchResultCard(
      color: color,
      density: SearchResultDensity.row,
      prefix: SearchResultIconTile(
        icon: const Icon(Icons.add_rounded),
        loading: loading,
      ),
      selected: selected,
      focused: focused,
      onTap: onTap,
      content: const SearchResultSummary(
        name: SearchResultTitle(title: "Create Organization"),
        kindLabel: "command",
      ),
      suffix: switch (shortcutActivator) {
        null => null,
        final activator => SearchResultShortcut(activator: activator),
      },
    );
  }
}
