import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "organization_places.freezed.dart";

/// What takes up one place among a person's organizations.
@freezed
sealed class OrganizationPlace with _$OrganizationPlace {
  /// An organization they are in.
  const factory OrganizationPlace.joined(
    skir.Organization organization, {
    @Default(PlaceMotion.stands) PlaceMotion motion,
  }) = JoinedPlace;

  /// One they asked to join, which has not answered yet.
  const factory OrganizationPlace.asked(
    skir.UserJoinRequest request, {
    @Default(PlaceMotion.stands) PlaceMotion motion,
  }) = AskedPlace;

  const OrganizationPlace._();

  /// Stays the same when a request is accepted.
  skir.RecordId get id => switch (this) {
    JoinedPlace(:final organization) => organization.organizationId,
    AskedPlace(:final request) => request.organizationId,
  };

  String get name => switch (this) {
    JoinedPlace(:final organization) => organization.name,
    AskedPlace(:final request) => request.organizationName,
  };

  String get logoUrl => switch (this) {
    JoinedPlace(:final organization) => organization.logoUrl,
    AskedPlace(:final request) => request.organizationLogoUrl,
  };
}

enum PlaceMotion {
  /// It just came.
  comes,
  stands,

  /// What it held is gone. The place closes once a person saw it go.
  leaves,
}

/// Where everything goes, given the places [before]. Nothing that a person saw
/// moves without a reason.
///
/// An accepted request becomes the organization in the same place, also when
/// the request goes a moment before the organization comes. A new organization
/// goes after the others and before what still waits.
List<OrganizationPlace> arrangeOrganizations({
  required List<skir.Organization> organizations,
  required List<skir.UserJoinRequest> requests,
  List<OrganizationPlace>? before,
}) {
  final joined = {
    for (final organization in organizations)
      organization.organizationId: organization,
  };
  final asked = {
    for (final request in requests)
      if (!request.isExpired && !joined.containsKey(request.organizationId))
        request.organizationId: request,
  };
  final motion = before == null ? PlaceMotion.stands : PlaceMotion.comes;
  final places = [
    for (final place in before ?? const <OrganizationPlace>[])
      if (joined.remove(place.id) case final organization?)
        OrganizationPlace.joined(organization, motion: place.motion.kept)
      else if (asked.remove(place.id) case final request?)
        OrganizationPlace.asked(request, motion: place.motion.kept)
      else
        place.copyWith(motion: PlaceMotion.leaves),
  ];
  return places
    ..insertAll(places.lastIndexWhere((place) => place is JoinedPlace) + 1, [
      for (final organization in joined.values)
        OrganizationPlace.joined(organization, motion: motion),
    ])
    ..addAll([
      for (final request in asked.values)
        OrganizationPlace.asked(request, motion: motion),
    ]);
}

/// The same places once everything that moved is where it goes.
List<OrganizationPlace> settleOrganizations(List<OrganizationPlace> places) => [
  for (final place in places)
    if (place.motion != PlaceMotion.leaves)
      place.copyWith(motion: PlaceMotion.stands),
];

extension on PlaceMotion {
  PlaceMotion get kept =>
      this == PlaceMotion.leaves ? PlaceMotion.stands : this;
}
