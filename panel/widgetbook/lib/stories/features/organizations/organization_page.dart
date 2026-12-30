import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// [page] of Acme, through the organization's real route.
PageRouteInfo organizationPage(PageRouteInfo page) =>
    OrganizationRoute(organizationId: acme.organizationId.id, children: [page]);
