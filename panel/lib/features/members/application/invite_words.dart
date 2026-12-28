import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// An invite link told by what it does, since its code says nothing.
extension InviteWords on skir.JoinCode {
  bool get asksFirst => autoAccept.roleIds.isEmpty;

  /// What happens to whoever opens it. A role that is not in [catalog] is not
  /// named.
  String purpose(Iterable<skir.OrganizationRole> catalog) {
    if (asksFirst) return "Asks first";
    final names = [
      for (final role in catalog)
        if (autoAccept.roleIds.contains(role.roleId)) role.name,
    ];
    return names.isEmpty
        ? "Lets someone in"
        : "Lets someone in as ${names.spoken}";
  }

  String get reuse => singleUse ? "Works once" : "Works more often";
}

extension SpokenNames on List<String> {
  /// The names in a sentence, such as "Admin, Editor and Writer".
  String get spoken => switch (this) {
    [] => "",
    [final only] => only,
    [...final first, final last] => "${first.join(", ")} and $last",
  };
}
