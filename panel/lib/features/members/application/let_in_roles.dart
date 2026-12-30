import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "let_in_roles.g.dart";

/// The roles that whoever is let in next gets.
///
/// It begins with what the organization gives newcomers. A choice counts for
/// the requests it was made for: it stays while they are answered or run out,
/// and the next request selected begins again.
@riverpod
class LetInRoles extends _$LetInRoles {
  Set<skir.RecordId>? _chosen;

  @override
  List<skir.OrganizationRole> build() {
    ref.listen(selectionProvider, (before, now) {
      if (now.every((before ?? const []).contains)) return;
      _chosen = null;
      state = _roles;
    });
    ref.watch(organizationRolesProvider);
    return _roles;
  }

  List<skir.OrganizationRole> get _roles => [
    for (final role
        in ref.read(organizationRolesProvider).value ??
            const <skir.OrganizationRole>[])
      if (role.assignable &&
          (_chosen?.contains(role.roleId) ?? role.defaultRole))
        role,
  ];

  void change(skir.OrganizationRole role, {required bool holds}) {
    _chosen = {
      for (final other in state)
        if (other.roleId != role.roleId) other.roleId,
      if (holds) role.roleId,
    };
    state = _roles;
  }
}
