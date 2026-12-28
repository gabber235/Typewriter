import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// An invite link told by what it does, since its code says nothing.
extension InviteWords on skir.JoinCode {
  bool get asksFirst => autoAccept.roleIds.isEmpty;

  /// What it does for whom, such as "Lets one person in".
  String get purpose => switch ((asksFirst, singleUse)) {
    (true, true) => "Lets one person ask to join",
    (true, false) => "Lets anyone ask to join",
    (false, true) => "Lets one person in",
    (false, false) => "Lets anyone in",
  };

  /// How often it brought someone, such as "used 12 times".
  String get usage => switch (uses) {
    0 => "not used yet",
    1 => "used once",
    _ => "used $uses times",
  };

  /// Whoever made it, as long as they are one of [members].
  skir.OrganizationMember? makerIn(Iterable<skir.OrganizationMember> members) =>
      members.firstWhereOrNull((member) => member.userId == createdBy);

  /// Who made it, such as "Grace". [you] is the id of whoever reads it.
  String makerAmong(
    Iterable<skir.OrganizationMember> members, {
    required String? you,
  }) => switch (makerIn(members)) {
    _ when createdBy == null => "a deleted account",
    null => "someone who left",
    final maker when maker.userId.id == you => "you",
    final maker => maker.name?.nullIfEmpty ?? "someone without a name",
  };

  /// What it means for the organization that someone opens it.
  String get consequence => asksFirst
      ? "You still decide whether they get in, and with which roles."
      : "Whoever opens it is a member at once. Only send it to people you "
            "trust.";

  /// The roles it gives, in the order of [catalog]. One that is not in there is
  /// left out.
  List<skir.OrganizationRole> rolesIn(
    Iterable<skir.OrganizationRole> catalog,
  ) => [
    for (final role in catalog)
      if (autoAccept.roleIds.contains(role.roleId)) role,
  ];
}

extension SpokenNames on List<String> {
  /// The names in a sentence, such as "Admin, Editor and Writer".
  String get spoken => switch (this) {
    [] => "",
    [final only] => only,
    [...final first, final last] => "${first.join(", ")} and $last",
  };
}
