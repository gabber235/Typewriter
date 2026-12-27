import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Dropdown role editor for table and bulk member actions.
///
/// It observes the live role catalog, disables protected roles, and emits only
/// selection intent. The caller decides whether that intent targets one member
/// or a captured bulk selection and owns mutation errors.
class RoleMultiselectDropdown extends ConsumerWidget {
  const RoleMultiselectDropdown({
    required this.selectedRoles,
    required this.onRolesChanged,
    required this.placeholder,
    super.key,
  });

  final List<skir.OrganizationRole> selectedRoles;
  final ValueChanged<List<skir.OrganizationRole>> onRolesChanged;
  final String? placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rolesAsync = ref.watch(organizationRolesProvider);
    return rolesAsync(
      name: "Roles",
      builder: (availableRoles) {
        return MultiDropdown<skir.OrganizationRole>(
          semanticLabel: "Roles",
          look: FieldLook(hint: placeholder),
          choices: [
            for (final role in availableRoles)
              Choice(
                value: role,
                label: role.name,
                color: role.displayColor,
                enabled: role.assignable,
                note: role.assignable ? null : "${role.name} is not assignable",
              ),
          ],
          selected: selectedRoles,
          onChanged: onRolesChanged,
        );
      },
      loading: const ShimmerBox(height: 40),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}
