import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "organization_draft.freezed.dart";
part "organization_draft.g.dart";

/// What the founder changed of the open organization and did not apply yet.
/// What is null stays as it is.
@freezed
abstract class OrganizationDraft with _$OrganizationDraft {
  const factory OrganizationDraft({
    String? name,

    /// Whether [draftedPicture] is another one.
    @Default(false) bool picture,

    /// Why the server refused the name or the picture, until that changes.
    String? nameRefusal,
    String? pictureRefusal,
  }) = _OrganizationDraft;
  const OrganizationDraft._();

  bool changes(skir.Organization organization) =>
      nameOf(organization) != organization.name || picture;

  String nameOf(skir.Organization organization) => name ?? organization.name;
}

/// The picture of the open organization as the founder has it now. It only goes
/// to the server when the draft is applied.
@Riverpod(keepAlive: true)
Raw<PictureDraft> draftedPicture(Ref ref) {
  ref.watch(localWorkScopeProvider);
  final picture = PictureDraft.unknown();
  ref.onDispose(picture.dispose);
  return picture;
}

/// The draft of the open organization.
///
/// Everybody in the organization sees the name and the picture, and no other
/// organization may have the same name, so a half typed one never leaves the
/// panel. The draft stays while a person looks at another page. It is no work
/// in the inbox: the page tells by itself how it goes. Leaving the organization
/// or signing out loses it, so that asks first, see [_DraftProtection].
@Riverpod(keepAlive: true)
class OrganizationDrafting extends _$OrganizationDrafting {
  @override
  OrganizationDraft build() {
    final user = ref.watch(localWorkScopeProvider).userId;
    final picture = ref.watch(draftedPictureProvider);
    void changed() =>
        state = state.copyWith(picture: picture.changed, pictureRefusal: null);
    picture.addListener(changed);
    ref.onDispose(() => picture.removeListener(changed));

    final work = ref.read(localWorkProvider.notifier);
    final protection = _DraftProtection(user);
    final lease = work.lease(work.register(protection));
    ref
      ..onDispose(lease.release)
      ..onDispose(
        work.observe(
          organizationProvider,
          (organization) => protection.heed(saved: organization.value),
        ),
      );
    listenSelf((_, draft) => protection.heed(draft: draft));
    return const OrganizationDraft();
  }

  void rename(String name) =>
      state = state.copyWith(name: name, nameRefusal: null);

  /// The server refused the [name] or the [picture] and said why.
  void refuse({String? name, String? picture}) =>
      state = state.copyWith(nameRefusal: name, pictureRefusal: picture);

  void discard() {
    ref.read(draftedPictureProvider).discard();
    state = const OrganizationDraft();
  }

  /// The server took it, with the picture at [logoUrl].
  void applied({required String logoUrl}) {
    state = const OrganizationDraft();
    ref.read(draftedPictureProvider).follow(logoUrl);
  }
}

/// Makes the panel ask before the founder loses a changed [OrganizationDraft].
/// Nobody else can apply one, so it holds nobody else back.
final class _DraftProtection extends ChangeNotifier implements WorkDriver {
  _DraftProtection(this._user);

  final String? _user;
  OrganizationDraft _draft = const OrganizationDraft();
  skir.Organization? _saved;
  var _needed = false;
  var _ended = false;

  /// Hears what changed of the draft or of the organization it is about.
  void heed({OrganizationDraft? draft, skir.Organization? saved}) {
    _draft = draft ?? _draft;
    final organization = _saved = saved ?? _saved;
    final needed =
        organization != null &&
        organization.isFoundedBy(_user) &&
        _draft.changes(organization);
    if (_ended || needed == _needed) return;
    _needed = needed;
    notifyListeners();
  }

  @override
  final id = const WorkDriverId(domain: "organization draft", scope: "open");

  @override
  WorkDriverSnapshot get snapshot => WorkDriverSnapshot(
    entries: [
      if (_needed)
        WorkEntryState(
          id: WorkEntryId(driver: id, identity: "draft"),
          label: "Organization settings",
          phase: "Not applied yet",
          blocksNavigation: true,
        ),
    ],
  );

  @override
  Future<void> save(WorkEntryId entry) async {}

  @override
  bool discard(WorkEntryId entry) => false;

  @override
  Future<void> retry(WorkEntryId entry) async {}

  @override
  void dispose() {
    _ended = true;
    super.dispose();
  }
}
