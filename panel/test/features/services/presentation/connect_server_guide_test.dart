import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_testkit/testing.dart";

const _bindSubject = "cloud.to.user.ada.organization.acme.services.bind";
const _token = "Registration token";

final _discord = service(
  "discord",
  name: "discord_bridge",
  role: skir.ServiceRole.createCustom(name: "discord", version: "1.0.0"),
  organization: acme.organizationId,
  createdAt: DateTime.utc(2026, 8, 20),
);

void main() {
  testWidgets("an organization without servers is guided to its first one", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);

    await panel.tapOn(panel.labeled("The plugin is in place").first);
    await panel.tapOn(panel.labeled("I see a token").first);
    await panel.field(_token).type("ABCDE12345");
    await panel.settle();

    expect(panel.world.nats.requestsTo(_bindSubject), hasLength(1));
    expect(panel.shows("Service 1 is connected"), isTrue);

    await panel.tapOn(panel.labeled("Show my servers").first);

    expect(panel.services.cards, hasLength(1));
  });

  testWidgets("a token is found in the line the console prints", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);

    await panel.tapOn(panel.labeled("I already have a token").first);
    await panel.field(_token).type("Registration Token: ABCDE12345");
    await panel.settle();

    expect(panel.world.nats.requestsTo(_bindSubject), hasLength(1));
  });

  testWidgets("half a token is never sent", (tester) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);

    await panel.tapOn(panel.labeled("I already have a token").first);
    await panel.field(_token).type("abcde");
    await panel.settle();
    await panel.tapOn(panel.labeled("Connect").first);

    expect(panel.world.nats.requestsTo(_bindSubject), isEmpty);
    expect(panel.shows("A token has 10 letters and numbers"), isTrue);
  });

  testWidgets("an organization with servers connects another one", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(services: [_discord]),
    ]);
    expect(panel.shows("I already have a token"), isFalse);

    await panel.tapOn(panel.labeled("Connect a server").first);
    await panel.settle();
    await panel.tapOn(panel.labeled("I already have a token").first);
    await panel.field(_token).type("ABCDE12345");
    await panel.settle();
    await panel.tapOn(panel.labeled("Show my servers").first);
    await panel.settle();

    expect(panel.shows("Service 1 is connected"), isFalse);
    expect(panel.services.cards, hasLength(2));
  });
}
