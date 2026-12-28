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
  ref.watch(organizationIdProvider);
  final picture = PictureDraft.unknown();
  ref.onDispose(picture.dispose);
  return picture;
}

/// The draft of the open organization.
///
/// Everybody in the organization sees the name and the picture, and no other
/// organization may have the same name, so a half typed one never leaves the
/// panel. The draft stays while a person looks at another page. It is no work
/// in the inbox: the page tells by itself how it goes.
@Riverpod(keepAlive: true)
class OrganizationDrafting extends _$OrganizationDrafting {
  @override
  OrganizationDraft build() {
    ref.watch(organizationIdProvider);
    final picture = ref.watch(draftedPictureProvider);
    void changed() =>
        state = state.copyWith(picture: picture.changed, pictureRefusal: null);
    picture.addListener(changed);
    ref.onDispose(() => picture.removeListener(changed));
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
