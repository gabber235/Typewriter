import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "person.freezed.dart";

/// What a [PersonPicture] needs to show someone.
@freezed
abstract class PersonLook with _$PersonLook {
  const factory PersonLook({required String name, required String picture}) =
      _PersonLook;
}

/// People without a name or picture still have to be told apart.
String _picture(String? url, skir.RecordId user) =>
    url?.nullIfEmpty ?? "$userIconUrl&seed=${user.id}";

extension JoinRequestPerson on skir.OrganizationJoinRequest {
  String get shownName => userName?.nullIfEmpty ?? "Someone without a name";
  PersonLook get picture => PersonLook(
    name: shownName,
    picture: _picture(userAvatarUrl, this.userId),
  );
}

extension MemberPerson on skir.OrganizationMember {
  String get shownName => name?.nullIfEmpty ?? "Someone without a name";
  PersonLook get picture =>
      PersonLook(name: shownName, picture: _picture(avatarUrl, this.userId));
}
