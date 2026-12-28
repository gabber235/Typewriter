import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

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

  /// When it stops working by itself, besides its time.
  String get reuse => singleUse ? "Works once" : "Works every time";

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
