import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The numbers of an organization, from its first day up to many thousands.
@widgetbook.UseCase(
  name: "The desk",
  type: OrganizationDesk,
  path: "Organization/Settings",
)
Widget organizationDeskUseCase(BuildContext context) {
  final size = context.knobs.object.dropdown(
    label: "Size",
    options: _Size.values,
    labelBuilder: (size) => size.label,
    initialOption: _Size.hundred,
  );
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 520,
    min: 300,
    max: 664,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => ColoredBox(
          color: context.colors.surface,
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(context.spacing.space6),
              child: SizedBox(
                width: width,
                child: size.desk(Generator(context.knobs.seed())),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

enum _Size {
  loading("Loading"),
  firstDay("The first day"),
  team(
    "A team",
    days: 290,
    people: 12,
    fresh: 2,
    services: 6,
    dark: 1,
    hosts: 5,
    realms: 3,
    links: 1,
    cameIn: 4,
  ),
  hundred(
    "A hundred of everything",
    days: 1460,
    people: 100,
    fresh: 14,
    services: 100,
    dark: 7,
    hosts: 100,
    realms: 100,
    links: 100,
    cameIn: 100,
  ),
  thousands(
    "Thousands",
    days: 3650,
    people: 12480,
    fresh: 1312,
    services: 2150,
    dark: 430,
    hosts: 640,
    realms: 1024,
    links: 318,
    cameIn: 11096,
  );

  const _Size(
    this.label, {
    this.days = 0,
    this.people = 1,
    this.fresh = 0,
    this.services = 0,
    this.dark = 0,
    this.hosts = 0,
    this.realms = 0,
    this.links = 0,
    this.cameIn = 0,
  });

  final String label;
  final int days;
  final int people;
  final int fresh;
  final int services;
  final int dark;
  final int hosts;
  final int realms;
  final int links;
  final int cameIn;

  static List<DeskLamp> _lamps(String name, int amount, int dark) => [
    for (var number = 0; number < amount; number++)
      DeskLamp("$name ${number + 1}", on: (number * 37 + 11) % amount >= dark),
  ];

  OrganizationDesk desk(Generator generator) => OrganizationDesk(
    founded: clock.now().subtract(Duration(days: days)),
    size: this == loading
        ? const OrganizationSize()
        : OrganizationSize(
            people: people,
            newPeople: fresh,
            services: services,
            servicesOnline: services - dark,
            hosts: hosts,
            realms: realms,
            inviteLinks: links,
            inviteLinkUses: cameIn,
          ),
    people: [
      // The desk never shows more of them.
      for (final member in storyMembers(generator, min(people, 12)))
        member.picture,
    ],
    services: _lamps("Server", services, dark),
    hosts: _lamps("Host", hosts, min(dark, hosts)),
  );
}
