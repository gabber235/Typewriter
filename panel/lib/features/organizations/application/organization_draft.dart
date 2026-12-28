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
    String? picture,

    /// Why the server refused the name or the picture, until that changes.
    String? nameRefusal,
    String? pictureRefusal,
  }) = _OrganizationDraft;
  const OrganizationDraft._();

  bool changes(skir.Organization organization) =>
      nameOf(organization) != organization.name ||
      pictureOf(organization) != organization.logoUrl;

  String nameOf(skir.Organization organization) => name ?? organization.name;

  String pictureOf(skir.Organization organization) =>
      picture ?? organization.logoUrl;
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
    return const OrganizationDraft();
  }

  void rename(String name) =>
      state = state.copyWith(name: name, nameRefusal: null);

  void choosePicture(String picture) =>
      state = state.copyWith(picture: picture, pictureRefusal: null);

  /// The server refused the [name] or the [picture] and said why.
  void refuse({String? name, String? picture}) =>
      state = state.copyWith(nameRefusal: name, pictureRefusal: picture);

  void discard() => state = const OrganizationDraft();
}
