import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/traits/session.dart";

/// The People page of [organization], Acme unless another is given.
PanelLocation peoplePage([skir.Organization? organization]) =>
    PanelLocation.route(
      OrganizationRoute(
        organizationId: (organization ?? acme).organizationId.id,
        children: const [PeopleRoute()],
      ),
    );

/// The settings of [organization], Acme unless another is given.
PanelLocation organizationSettings([skir.Organization? organization]) =>
    PanelLocation.route(
      OrganizationRoute(
        organizationId: (organization ?? acme).organizationId.id,
        children: const [OrganizationSettingsRoute()],
      ),
    );
