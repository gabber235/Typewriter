import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "founder_news.g.dart";

/// The organizations somebody else made this person the founder of, and who did
/// not hear it yet.
///
/// This device remembers who the founder of each organization was, so it is
/// told once, also when it happened while the panel was closed.
@riverpod
class FounderNews extends _$FounderNews {
  static String storageKey(String user) => "founders:$user";

  @override
  List<skir.Organization> build() {
    final user = ref.watch(userIdProvider).value;
    final organizations = ref.watch(organizationsProvider).value;
    if (user == null || organizations == null) return const [];
    final known = _read(user);
    final news = [
      for (final organization in organizations)
        if (organization.isFoundedBy(user))
          if (known[organization.organizationId.id] case final before?
              when before != organization.founderId.id)
            organization,
    ];
    // What was not told yet stays as it was.
    _write(user, {
      for (final organization in organizations)
        organization.organizationId.id: news.contains(organization)
            ? known[organization.organizationId.id]!
            : organization.founderId.id,
    });
    return news;
  }

  /// The person heard about [organization].
  void told(skir.Organization organization) {
    if (ref.read(userIdProvider).value case final user?) {
      _write(user, {
        ..._read(user),
        organization.organizationId.id: organization.founderId.id,
      });
    }
    state = [
      for (final other in state)
        if (other.organizationId != organization.organizationId) other,
    ];
  }

  Map<String, String> _read(String user) {
    final stored = ref.read(deviceStorageProvider).getItem(storageKey(user));
    if (stored == null) return const {};
    try {
      return (jsonDecode(stored) as Map).cast<String, String>();
    } on Object {
      // Somebody else wrote there. It begins anew.
      return const {};
    }
  }

  void _write(String user, Map<String, String> founders) => ref
      .read(deviceStorageProvider)
      .setItem(storageKey(user), jsonEncode(founders));
}
