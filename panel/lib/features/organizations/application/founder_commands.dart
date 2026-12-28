import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "founder_commands.g.dart";

/// What the server says to someone who handed the organization over meanwhile.
const notFounderAnymore = "You are no longer the founder, so nothing changed.";

/// The server refused the name or the picture of the draft. The fields tell it.
final class DraftRefusal implements ToldFailure {
  const DraftRefusal(this.message);

  @override
  final String message;
}

/// What only the founder does.
///
/// Whoever calls these tells how it went, in the place where a person asked for
/// it. So they are requests of their own and never work in the inbox.
extension FounderCommands on ProviderContainer {
  /// Gives [organization] the name and the picture of the draft.
  ///
  /// Throws a [DraftRefusal] when the name or the picture was refused, which
  /// the draft then tells as well.
  Future<void> applyDraft(skir.Organization organization) async {
    final drafting = read(organizationDraftingProvider.notifier);
    final draft = read(organizationDraftingProvider);
    final name = draft.nameOf(organization);
    final logoUrl = draft.picture
        ? await read(draftedPictureProvider).store(read(ownPicturesProvider))
        : organization.logoUrl;
    final response = await _ask(
      (user) => skir.UpdateOrganizationRequest(
        expectedRevision: organization.revision,
        name: name,
        logoUrl: logoUrl.nullIfEmpty,
      ).operation(userId: user, organizationId: organization.organizationId),
    );
    // A draft of another organization has nothing to do with this answer.
    final here = read(organizationIdProvider) == organization.organizationId;
    Never refuseName(String refusal) {
      if (here) drafting.refuse(name: refusal);
      throw DraftRefusal(refusal);
    }

    switch (response) {
      case skir.UpdateOrganizationResponse_successWrapper(:final value):
        read(organizationsProvider.notifier).accept(value.event);
        if (here) drafting.applied(logoUrl: logoUrl);
      case skir.UpdateOrganizationResponse_nameTakenErrorWrapper():
        refuseName(
          "Another organization is called ${name.formatted}. Choose another "
          "name.",
        );
      case skir.UpdateOrganizationResponse_validationErrorWrapper(
        value: skir.OrganizationUpdateValidationError.nameInvalid,
      ):
        refuseName(organizationNameRule);
      case skir.UpdateOrganizationResponse_validationErrorWrapper():
        const refusal = "This picture cannot be used. Choose another one.";
        if (here) drafting.refuse(picture: refusal);
        throw const DraftRefusal(refusal);
      case skir.UpdateOrganizationResponse_conflictErrorWrapper():
        throw const ToldFailure(
          "It was changed elsewhere meanwhile. Look at it and apply again.",
        );
      case skir.UpdateOrganizationResponse_notFounderErrorWrapper():
        throw const ToldFailure(notFounderAnymore);
      case skir.UpdateOrganizationResponse_internalErrorWrapper():
        throw ApiException.internalServerError();
      case skir.UpdateOrganizationResponse_unknown():
        throw ApiException.unknownResponseMessage();
    }
  }

  /// Makes [member] the founder of [organization] instead of the user.
  ///
  /// The members learn it through their own projection. A refusal is a
  /// [ToldFailure] that says what a person can do about it.
  Future<void> handOver(
    skir.RecordId organization,
    skir.OrganizationMember member,
  ) async {
    final response = await _ask(
      (user) =>
          skir.TransferOrganizationRequest(userId: member.userId)
              .operation(userId: user, organizationId: organization),
    );
    switch (response) {
      case skir.TransferOrganizationResponse_successWrapper(:final value):
        read(organizationsProvider.notifier).accept(value.event);
      case skir.TransferOrganizationResponse_notFounderErrorWrapper():
        throw const ToldFailure(notFounderAnymore);
      case skir.TransferOrganizationResponse_userNotMemberErrorWrapper():
        throw ToldFailure(
          "${member.shownName} is no longer a member. Choose someone else.",
        );
      case skir.TransferOrganizationResponse_alreadyFounderErrorWrapper():
        throw ToldFailure("${member.shownName} is the founder already.");
      case skir.TransferOrganizationResponse_invalidRecordIdErrorWrapper(
        :final value,
      ):
        throw ApiException.invalidRecordId(value);
      case skir.TransferOrganizationResponse_internalErrorWrapper():
        throw ApiException.internalServerError();
      case skir.TransferOrganizationResponse_unknown():
        throw ApiException.unknownResponseMessage();
    }
  }

  /// Deletes [organization] for everybody in it.
  Future<void> deleteOrganization(skir.RecordId organization) async {
    // The removal arrives before the answer and takes the panel out of here.
    final farewells = read(organizationFarewellsProvider.notifier)
      ..say(organization);
    try {
      final response = await _ask(
        (user) => skir.DeleteOrganizationRequest().operation(
          userId: user,
          organizationId: organization,
        ),
      );
      switch (response) {
        case skir.DeleteOrganizationResponse_successWrapper(:final value):
          read(organizationsProvider.notifier).accept(value.event);
        case skir.DeleteOrganizationResponse_notFounderErrorWrapper():
          throw const ToldFailure(notFounderAnymore);
        case skir.DeleteOrganizationResponse_internalErrorWrapper():
          throw ApiException.internalServerError();
        case skir.DeleteOrganizationResponse_unknown():
          throw ApiException.unknownResponseMessage();
      }
    } on Object {
      farewells.takeBack(organization);
      rethrow;
    }
  }

  Future<TResponse> _ask<TResponse>(
    SkirRouteOperation<TResponse> Function(String user) command,
  ) async {
    final session = read(resourceSessionProvider);
    final operation = command(session.requireUserId());
    try {
      return await session.transport.request(
        operation.subject,
        operation.requestBytes,
        operation.responseSerializer,
      );
    } on NatsClientException {
      throw const ToldFailure(
        "The server did not answer. Check your connection and try again.",
      );
    }
  }
}

/// The organizations this person deleted, so nobody tells them they lost
/// access to those.
@Riverpod(keepAlive: true)
class OrganizationFarewells extends _$OrganizationFarewells {
  @override
  Set<skir.RecordId> build() => const {};

  void say(skir.RecordId organization) => state = {...state, organization};

  void takeBack(skir.RecordId organization) =>
      state = {...state}..remove(organization);
}
