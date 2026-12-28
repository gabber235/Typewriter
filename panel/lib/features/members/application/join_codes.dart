import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "join_codes.freezed.dart";
part "join_codes.g.dart";

/// The two expiration policies accepted by join code generation.
///
/// [never] creates a code without an expiry. [duration] is validated by the
/// service and by the duration input before the request is sent.
@freezed
sealed class JoinCodeExpiration with _$JoinCodeExpiration {
  const factory JoinCodeExpiration.never() = JoinCodeExpirationNever;
  const factory JoinCodeExpiration.duration(Duration duration) =
      JoinCodeExpirationDuration;
}

/// Panel intent used to generate an invitation code.
///
/// Defaults favor a one time code that expires after seven days and does not
/// auto accept members. The settings UI edits this value locally. It becomes
/// server state only when a membership command is executed.
@freezed
abstract class JoinCodeOptions with _$JoinCodeOptions {
  const factory JoinCodeOptions({
    @Default(true) bool singleUse,
    @Default(JoinCodeExpiration.duration(Duration(days: 7)))
    JoinCodeExpiration expiration,
    @Default([]) List<skir.RecordId> autoAcceptRoleIds,
  }) = _JoinCodeOptions;
}

/// Owns the panel's live read model of invitation codes for the selected organization.
///
/// The provider waits for authentication and organization selection, then
/// watches the service for one snapshot followed by sequenced add, update and
/// remove changes. Duplicate changes are ignored. A sequence gap invalidates the
/// provider so the next subscription can recover from a fresh snapshot.
/// [MembershipResourceRepository] owns commands and supplies confirmed facts.
/// Derived visibility hides expired and pending rows without changing this
/// authoritative snapshot.
@riverpod
class OrganizationJoinCodes extends _$OrganizationJoinCodes {
  final _sequenceState = SequencedCollection<List<skir.JoinCode>>();

  @override
  Stream<List<skir.JoinCode>> build() {
    final organizationId = ref.watch(organizationIdProvider);
    if (organizationId == null) return Stream.value(const []);
    return ref.watchSignedIn(
      signedOut: const [],
      (userId) =>
          skir.WatchOrganizationJoinCodesRequest().watch<List<skir.JoinCode>>(
            ref,
            userId: userId,
            organizationId: organizationId,
            snapshot: (response) => _joinCodeSnapshot(response).values.toList(),
            reduce: _reduceJoinCodes,
            confirmedEvents: ref
                .watch(membershipResourceRepositoryProvider(organizationId))
                .codes,
            reconciliation: ProjectionReconciliation.sequenced(
              snapshotSequence: (response) =>
                  _joinCodeSnapshot(response).sequence,
              eventSequence: (event) => event.sequence,
              sequenceState: _sequenceState,
            ),
          ),
    );
  }
}

skir.OrganizationJoinCodesSnapshot _joinCodeSnapshot(
  skir.WatchOrganizationJoinCodesResponse response,
) => switch (response) {
  skir.WatchOrganizationJoinCodesResponse_snapshotWrapper(:final value) =>
    value,
  skir.WatchOrganizationJoinCodesResponse_unknown() =>
    throw ApiException.unknownResponseMessage(),
  skir.WatchOrganizationJoinCodesResponse_internalErrorWrapper() =>
    throw ApiException.internalServerError(),
  skir.WatchOrganizationJoinCodesResponse_changedWrapper() => throw StateError(
    "Snapshot request returned a delta",
  ),
};

// The reducer is shared by initial event delivery and mutation responses so
// both paths apply every change with the same ordering and identity
// rules.
List<skir.JoinCode> _reduceJoinCodes(
  List<skir.JoinCode> codes,
  skir.OrganizationJoinCodesChanged event,
) {
  return event.changes.fold(codes, (current, change) {
    return switch (change) {
      skir.OrganizationJoinCodesChange_unknown() =>
        throw ApiException.unknownResponseMessage(),
      skir.OrganizationJoinCodesChange_addWrapper(:final value) ||
      skir.OrganizationJoinCodesChange_updateWrapper(
        :final value,
      ) => current.upsertByKey((code) => code.code, value),
      skir.OrganizationJoinCodesChange_removeWrapper(:final value) =>
        current.where((code) => code.code != value).toList(),
    };
  });
}
