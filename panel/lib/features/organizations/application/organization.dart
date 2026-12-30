import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "organization.g.dart";

/// Owns the current user's organization list projection.
///
/// The provider combines an initial snapshot with ordered change events. A
/// duplicate event is ignored, an ordered event updates the projection, and a
/// sequence gap invalidates the stream so the server snapshot can re establish
/// authority. Mutations apply their returned event immediately, avoiding a
/// second request while preserving the same sequence rules.
@riverpod
class Organizations extends _$Organizations {
  final _sequenceState = SequencedCollection<List<skir.Organization>>();

  @override
  Stream<List<skir.Organization>> build() => ref.watchSignedIn(
    signedOut: const [],
    (userId) =>
        skir.WatchUserOrganizationsRequest().watch<List<skir.Organization>>(
          ref,
          userId: userId,
          snapshot: (response) => response.readSnapshot().values.toList(),
          reduce: _reduceOrganizations,
          reconciliation: ProjectionReconciliation.sequenced(
            snapshotSequence: (response) => response.readSnapshot().sequence,
            eventSequence: (event) => event.sequence,
            sequenceState: _sequenceState,
          ),
        ),
  );

  /// Creates an organization for the authenticated user.
  ///
  /// On success, the returned user scoped change event is applied locally and the
  /// new organization identity is returned for navigation. Rejected responses
  /// become actionable [ApiException] values; unknown or internal responses stay
  /// uncertain so the shared mutation layer can expose recovery state.
  Future<skir.RecordId> createOrganization({
    required String name,
    required String logoUrl,
    ToldFailures? told,
  }) async {
    state.ensureReady();

    final userId = await ref.read(userIdProvider.future);
    if (userId == null) {
      throw ApiException.notAuthenticated();
    }

    final request = skir.CreateOrganizationRequest(
      name: name,
      logoUrl: logoUrl,
    );

    debugPrint(
      "Creating organization with name: '$name' and logoUrl: '$logoUrl'",
    );

    final response = await ref.mutateSkir(
      request.operation(userId: userId),
      label: "Create organization",
      told: told,
    );

    switch (response) {
      case skir.CreateOrganizationResponse_unknown():
        throw ApiException.unknownResponseMessage();
      case skir.CreateOrganizationResponse_internalErrorWrapper():
        throw ApiException.internalServerError();
      case skir.CreateOrganizationResponse_successWrapper(:final value):
        accept(value.event);
        return value.organization.organizationId;
    }
  }

  /// Takes in what a command answered, before or after the same event arrives
  /// from the server.
  void accept(skir.UserOrganizationsChanged event) {
    switch (_sequenceState.apply(
      sequence: event.sequence,
      reduce: (organizations) => _reduceOrganizations(organizations, event),
    )) {
      case SequencedEventResult.duplicate:
        return;
      case SequencedEventResult.applied:
        state = AsyncData(_sequenceState.value);
      case SequencedEventResult.gap:
        ref.invalidateSelf();
    }
  }
}

extension UserOrganizationsSnapshotReply
    on skir.WatchUserOrganizationsResponse {
  skir.UserOrganizationsSnapshot readSnapshot() => switch (this) {
    skir.WatchUserOrganizationsResponse_snapshotWrapper(:final value) => value,
    skir.WatchUserOrganizationsResponse_unknown() =>
      throw ApiException.unknownResponseMessage(),
    skir.WatchUserOrganizationsResponse_internalErrorWrapper() =>
      throw ApiException.internalServerError(),
    skir.WatchUserOrganizationsResponse_changedWrapper() => throw StateError(
      "Snapshot request returned a delta",
    ),
  };
}

List<skir.Organization> _reduceOrganizations(
  List<skir.Organization> organizations,
  skir.UserOrganizationsChanged event,
) {
  return event.changes.fold(organizations, (current, change) {
    return switch (change) {
      skir.UserOrganizationsChange_unknown() =>
        throw ApiException.unknownResponseMessage(),
      skir.UserOrganizationsChange_addWrapper(:final value) ||
      skir.UserOrganizationsChange_updateWrapper(
        :final value,
      ) => current.upsertByKey(
        (organization) => organization.organizationId,
        value,
      ),
      skir.UserOrganizationsChange_removeWrapper(:final value) =>
        current
            .where((organization) => organization.organizationId != value)
            .toList(),
    };
  });
}

/// Selects the routed organization from the user's canonical organization list.
///
/// This is a read projection, not a second organization cache. It stays null
/// until the route has an identity or the membership stream contains that
/// identity, which prevents nested pages from using stale organization data.
@riverpod
class Organization extends _$Organization {
  @override
  Future<skir.Organization?> build() async {
    final id = ref.watch(organizationIdProvider);
    if (id == null) {
      return null;
    }
    final organizations = await ref.watch(organizationsProvider.future);
    return organizations.firstWhereOrNull((org) => org.organizationId == id);
  }
}

/// An organization of which only its look is known, such as one a person was
/// invited to. Nobody is its founder.
skir.Organization organizationToShow({
  required skir.RecordId organizationId,
  required String name,
  required String logoUrl,
}) => skir.Organization(
  organizationId: organizationId,
  name: name,
  logoUrl: logoUrl,
  founderId: skir.recordId("user:nobody"),
  createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  revision: 0,
);

extension OrganizationFounder on skir.Organization {
  bool isFoundedBy(String? user) =>
      user != null && founderId == skir.recordId("user:$user");
}

/// Whether the signed in person is the founder of the open organization, who
/// alone may change, hand over and delete it.
///
/// Null while nobody knows yet.
@riverpod
bool? foundsOrganization(Ref ref) {
  final organization = ref.watch(organizationProvider).value;
  final user = ref.watch(userIdProvider).value;
  return organization == null || user == null
      ? null
      : organization.isFoundedBy(user);
}

/// The generated picture of an organization. Every [seed] gives another one.
String generateOrganizationIconUrl(String seed) {
  return "https://api.dicebear.com/9.x/shapes/webp?seed=$seed";
}

/// What the name of an organization is made of.
const organizationNameRule = "Use letters, numbers and spaces.";

/// What [name] still needs before an organization can have it, or null when it
/// is fine. The field already keeps every other letter out, see
/// [identifierInputFormatters].
String? organizationNameNeeds(String name) => switch (name) {
  "" => organizationNameRule,
  _ when name.startsWith("_") => "Start with a letter or a number.",
  _ when name.length == identifierMinimumLength - 1 => "One more letter.",
  _ when name.length < identifierMinimumLength => "Two more letters.",
  _ when name.endsWith("_") => "Now end with a letter or a number.",
  _ => null,
};
