import "package:typewriter_panel/typewriter_panel.dart";

part "organization_size.freezed.dart";
part "organization_size.g.dart";

/// How much there is in the open organization. What is not known yet is null.
@freezed
abstract class OrganizationSize with _$OrganizationSize {
  const factory OrganizationSize({
    int? people,
    int? services,
    int? realms,
    int? inviteLinks,
  }) = _OrganizationSize;
}

@riverpod
OrganizationSize organizationSize(Ref ref) => OrganizationSize(
  people: ref.watch(organizationMembersProvider).value?.length,
  services: ref.watch(canonicalServicesProvider).value?.length,
  realms: ref.watch(organizationTopologyProvider).value?.realms.length,
  inviteLinks: ref.watch(organizationJoinCodesProvider).value?.length,
);

/// Such as "1 service" or "3 services".
String countOf(int amount, String thing, {String? several}) =>
    "$amount ${amount == 1 ? thing : several ?? "${thing}s"}";
