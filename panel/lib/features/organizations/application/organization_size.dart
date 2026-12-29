import "package:typewriter_panel/typewriter_panel.dart";

part "organization_size.freezed.dart";
part "organization_size.g.dart";

/// How much there is in the open organization. What is not known yet is null.
@freezed
abstract class OrganizationSize with _$OrganizationSize {
  const factory OrganizationSize({
    int? people,

    /// Who joined in the last 30 days.
    int? newPeople,
    int? services,
    int? servicesOnline,
    int? hosts,
    int? realms,
    int? inviteLinks,

    /// How often somebody came in by an invite link that still works.
    int? inviteLinkUses,
  }) = _OrganizationSize;
}

@riverpod
OrganizationSize organizationSize(Ref ref) {
  final members = ref.watch(organizationMembersProvider).value;
  final services = ref.watch(canonicalServicesProvider).value;
  final topology = ref.watch(organizationTopologyProvider).value;
  final links = ref.watch(organizationJoinCodesProvider).value;
  final lately = clock.now().subtract(const Duration(days: 30));
  return OrganizationSize(
    people: members?.length,
    newPeople: members?.where((it) => it.joinedAt.isAfter(lately)).length,
    services: services?.length,
    servicesOnline: services == null
        ? null
        : ref.watch(serviceConnectionsProvider).values.where((it) => it).length,
    hosts: topology?.hosts.length,
    realms: topology?.realms.length,
    inviteLinks: links?.length,
    inviteLinkUses: links?.map((it) => it.uses).sum,
  );
}

/// Such as "1 service" or "3 services".
String countOf(int amount, String thing, {String? several}) =>
    "$amount ${amount == 1 ? thing : several ?? "${thing}s"}";
