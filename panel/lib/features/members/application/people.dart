import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "people.freezed.dart";
part "people.g.dart";

/// Everyone on the People page, and the links that bring in more.
@freezed
abstract class People with _$People {
  const factory People({
    required List<skir.OrganizationJoinRequest> requests,
    required List<skir.OrganizationMember> members,
    required List<skir.JoinCode> links,
    required List<skir.OrganizationRole> roles,
  }) = _People;

  const People._();

  /// The lists of the page as a person sees them, from top to bottom.
  List<List<PeopleIdentifier>> get lists => [
    [for (final request in requests) JoinRequestIdentifier(request.requestId)],
    [for (final member in members) MemberIdentifier(member.userId)],
    [for (final link in links) InviteLinkIdentifier(link.code)],
  ];

  /// The list that holds [item], or the members when nothing on the page is
  /// meant.
  List<PeopleIdentifier> listAround(SelectableIdentifier? item) =>
      lists.firstWhereOrNull((list) => list.contains(item)) ?? lists[1];
}

/// The page as one, since its groups would push each other around when they
/// came one by one.
@riverpod
AsyncValue<People> people(Ref ref) {
  final requests = ref.watch(visibleOrganizationJoinRequestsProvider);
  final members = ref.watch(visibleOrganizationMembersProvider);
  final links = ref.watch(visibleOrganizationJoinCodesProvider);
  final roles = ref.watch(organizationRolesProvider);
  for (final part in [requests, members, links, roles]) {
    if (part.mapUnready<People>() case final value?) return value;
  }
  return AsyncData(
    People(
      requests: requests.requireValue,
      members: members.requireValue,
      links: links.requireValue,
      roles: roles.requireValue,
    ),
  );
}
