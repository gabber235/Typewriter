import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Someone or something on the People page that a person can select.
///
/// It resolves through what the page shows. A request that ran out or a link
/// that is being revoked is therefore no longer found, and leaves the
/// selection together with its row.
sealed class PeopleIdentifier extends SelectableIdentifier {
  const PeopleIdentifier(this.record);

  final skir.RecordId record;

  @override
  String get id => record.id;

  @override
  Object get resourceId => record;

  AsyncValue<Selectable> _find<T>(
    AsyncValue<List<T>> all,
    skir.RecordId Function(T item) recordOf,
    Selectable Function(T item) select,
  ) {
    if (all.mapUnready<Selectable>() case final value?) return value;
    final item = all.requireValue.firstWhereOrNull(
      (item) => recordOf(item) == record,
    );
    return item == null
        ? AsyncError(SelectableNotFoundException(this), StackTrace.current)
        : AsyncData(select(item));
  }

  @override
  bool operator ==(Object other) =>
      other is PeopleIdentifier &&
      other.runtimeType == runtimeType &&
      other.record == record;

  @override
  int get hashCode => Object.hash(runtimeType, record);

  @override
  String toString() => "$runtimeType(${record.id})";
}

final class JoinRequestIdentifier extends PeopleIdentifier {
  const JoinRequestIdentifier(super.record);

  @override
  AsyncValue<Selectable> create(Ref ref) => _find(
    ref.watch(visibleOrganizationJoinRequestsProvider),
    (request) => request.requestId,
    (request) => JoinRequestSelectable(this, request),
  );
}

final class MemberIdentifier extends PeopleIdentifier {
  const MemberIdentifier(super.record);

  @override
  AsyncValue<Selectable> create(Ref ref) => _find(
    ref.watch(visibleOrganizationMembersProvider),
    (member) => member.userId,
    (member) => MemberSelectable(this, member),
  );
}

final class InviteLinkIdentifier extends PeopleIdentifier {
  const InviteLinkIdentifier(super.record);

  @override
  AsyncValue<Selectable> create(Ref ref) => _find(
    ref.watch(visibleOrganizationJoinCodesProvider),
    (link) => link.code,
    (link) => InviteLinkSelectable(this, link),
  );
}

/// What the page knows right now about a selected [PeopleIdentifier].
///
/// The operations for people recognize these by their type.
@immutable
sealed class PeopleSelectable<I extends PeopleIdentifier, T extends Object>
    extends InspectableSelectable<I> {
  const PeopleSelectable(this.id, this.record);

  @override
  final I id;
  final T record;

  @override
  List<SelectionCapability> get capabilities => const [];

  @override
  bool operator ==(Object other) =>
      other is PeopleSelectable && other.id == id && other.record == record;

  @override
  int get hashCode => Object.hash(id, record);
}

final class JoinRequestSelectable
    extends
        PeopleSelectable<JoinRequestIdentifier, skir.OrganizationJoinRequest> {
  const JoinRequestSelectable(super.id, super.record);

  @override
  String get name => record.shownName;

  @override
  InspectionContent buildInspection(InspectionBindingScope owners) =>
      InspectionContent(
        body: JoinRequestInspection(key: ValueKey(id), request: record),
      );

  @override
  InspectionContent? buildSharedInspection(
    List<InspectableSelectable> selection,
  ) => _shared<JoinRequestSelectable>(
    selection,
    (requests) => SeveralPeople(
      title: "${requests.length} people want to join",
      people: [for (final it in requests) it.record.picture],
    ),
  );
}

final class MemberSelectable
    extends PeopleSelectable<MemberIdentifier, skir.OrganizationMember> {
  const MemberSelectable(super.id, super.record);

  @override
  String get name => record.shownName;

  @override
  InspectionContent buildInspection(InspectionBindingScope owners) =>
      InspectionContent(
        body: MemberInspection(key: ValueKey(id), member: record),
      );

  @override
  InspectionContent? buildSharedInspection(
    List<InspectableSelectable> selection,
  ) => _shared<MemberSelectable>(
    selection,
    (members) => SeveralMembersInspection(
      members: [for (final it in members) it.record],
    ),
  );
}

final class InviteLinkSelectable
    extends PeopleSelectable<InviteLinkIdentifier, skir.JoinCode> {
  const InviteLinkSelectable(super.id, super.record);

  @override
  String get name => "Invite link";

  @override
  InspectionContent buildInspection(InspectionBindingScope owners) =>
      InspectionContent(
        body: InviteLinkInspection(key: ValueKey(id), link: record),
      );

  @override
  InspectionContent? buildSharedInspection(
    List<InspectableSelectable> selection,
  ) => _shared<InviteLinkSelectable>(
    selection,
    (links) => SeveralInviteLinksInspection(
      links: [for (final it in links) it.record],
    ),
  );
}

InspectionContent? _shared<S extends InspectableSelectable>(
  List<InspectableSelectable> selection,
  Widget Function(List<S> same) body,
) {
  final same = selection.whereType<S>().toList();
  return same.length == selection.length
      ? InspectionContent(body: body(same))
      : null;
}
