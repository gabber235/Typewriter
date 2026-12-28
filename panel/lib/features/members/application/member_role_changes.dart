import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "member_role_changes.g.dart";

/// How many of the selected members hold a role.
enum RoleHeld { none, some, all }

extension MemberRoles on Iterable<skir.OrganizationMember> {
  RoleHeld holding(skir.OrganizationRole role) {
    final held = where((member) => member.has(role)).length;
    if (held == 0) return RoleHeld.none;
    return held == length ? RoleHeld.all : RoleHeld.some;
  }

  /// Whether each of them keeps a role without [role], since nobody can be a
  /// member without one.
  bool canLose(skir.OrganizationRole role) =>
      every((member) => member.roles.any((it) => it.roleId != role.roleId));

  /// The roles any of them holds that only the organization itself gives.
  List<skir.OrganizationRole> get protectedRoles => {
    for (final member in this)
      for (final role in member.roles)
        if (!role.assignable) role.roleId: role,
  }.values.toList();
}

extension MemberRole on skir.OrganizationMember {
  /// Whether the organization cannot do without them, as with its founder.
  bool get alwaysStays => roles.any((role) => !role.assignable);

  bool has(skir.OrganizationRole role) =>
      roles.any((it) => it.roleId == role.roleId);

  skir.OrganizationMember withRoles(List<skir.OrganizationRole> roles) =>
      skir.OrganizationMember(
        userId: this.userId,
        name: name,
        email: email,
        avatarUrl: avatarUrl,
        roles: roles,
        joinedAt: joinedAt,
      );
}

/// The roles members get as soon as the server answers.
///
/// A change shows at once and is sent at once. Further changes wait for the
/// answer and then go out together, so quick ones never overwrite each other
/// with what the panel knew before. Members that end up with the same roles
/// share one command. A refused change is dropped, which brings back what the
/// server holds.
@Riverpod(keepAlive: true)
class MemberRoleChanges extends _$MemberRoleChanges {
  var _sending = false;

  @override
  Map<skir.RecordId, List<skir.OrganizationRole>> build() {
    // Another organization has other members.
    ref.watch(organizationIdProvider);
    return const {};
  }

  /// Gives [role] to all [members], or takes it from them. Their other roles
  /// stay as they are.
  ///
  /// Ends when everything is answered, with the first refusal. Changes made
  /// while others are sent end at once, and are answered for with those.
  Future<void> change(
    Iterable<skir.OrganizationMember> members,
    skir.OrganizationRole role, {
    required bool holds,
  }) async {
    state = {
      ...state,
      for (final member in members)
        member.userId: [
          for (final held in state[member.userId] ?? member.roles)
            if (held.roleId != role.roleId) held,
          if (holds) role,
        ],
    };
    if (_sending) return;
    _sending = true;
    try {
      await _sendAll();
    } finally {
      _sending = false;
    }
  }

  Future<void> _sendAll() async {
    final container = ref.container;
    (Object, StackTrace)? refused;
    while (ref.mounted && state.isNotEmpty) {
      final roles = state.values.first;
      final same = {
        for (final MapEntry(:key, :value) in state.entries)
          if (_sameRoles(value, roles)) key: value,
      };
      try {
        await container.executeMembership(
          container.membershipCommands.updateRoles(same.keys, roles),
          (response) => response.requireAccepted(),
        );
      } on Object catch (error, stackTrace) {
        refused ??= (error, stackTrace);
      }
      if (!ref.mounted) break;
      state = {
        for (final MapEntry(:key, :value) in state.entries)
          // One that changed again meanwhile still has to go out.
          if (!identical(same[key], value)) key: value,
      };
    }
    if (refused case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  static bool _sameRoles(
    List<skir.OrganizationRole> a,
    List<skir.OrganizationRole> b,
  ) => setEquals(
    {for (final role in a) role.roleId},
    {for (final role in b) role.roleId},
  );
}

/// The members with the roles a person already gave them, each in the order of
/// the organization, so that a chip never changes places.
@riverpod
AsyncValue<List<skir.OrganizationMember>> visibleOrganizationMembers(Ref ref) {
  final members = ref.watch(organizationMembersProvider);
  if (members.mapUnready<List<skir.OrganizationMember>>() case final value?) {
    return value;
  }
  final changes = ref.watch(memberRoleChangesProvider);
  final order = {
    for (final (index, role)
        in (ref.watch(organizationRolesProvider).value ?? const []).indexed)
      role.roleId: index,
  };
  return AsyncData([
    for (final member in members.requireValue)
      member.withRoles(
        (changes[member.userId] ?? member.roles).sortedBy(
          (role) => order[role.roleId] ?? order.length,
        ),
      ),
  ]);
}
