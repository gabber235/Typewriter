/// Organization projections, mutations, collaboration presence, and scoped resource owners.
///
/// Providers in this module own server reconciliation and lifecycle. Presentation
/// code consumes their state and invokes their operations without duplicating
/// transport or cache ownership.
library;

export "logo_color.dart";
export "organization.dart";
export "organization_creation.dart";
export "organization_places.dart";
export "organization_presence.dart";
export "own_picture.dart";
export "user_join_requests.dart";
