import "package:typewriter_panel/typewriter_panel.dart";

part "organization_creation.g.dart";

/// Whether the signed in person may make an organization of their own.
///
/// During the closed beta not everybody may. Nothing tells the panel who does
/// yet, so everybody may for now.
// TODO: Read this from the backend once it decides who may create.
@riverpod
bool mayCreateOrganizations(Ref ref) => true;

/// Whether the person just got to make organizations and did not hear it yet.
///
/// This device remembers who had to wait for it, so it is told once, also when
/// it happened while the panel was closed. Whoever never waited is not told.
@riverpod
class CreationUnlocked extends _$CreationUnlocked {
  static String storageKey(String user) => "waits_to_create:$user";

  @override
  bool build() {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return false;
    final storage = ref.watch(deviceStorageProvider);
    if (!ref.watch(mayCreateOrganizationsProvider)) {
      storage.setItem(storageKey(user), "true");
      return false;
    }
    return storage.getItem(storageKey(user)) != null;
  }

  /// The person heard it.
  void told() {
    if (ref.read(userIdProvider).value case final user?) {
      ref.read(deviceStorageProvider).removeItem(storageKey(user));
    }
    state = false;
  }
}
