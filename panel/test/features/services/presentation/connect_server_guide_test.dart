import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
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

    await panel.tapOn(panel.labeled("I added the plugin").first);
    await panel.tapOn(panel.labeled("I found the token").first);
    await panel.field(_token).type("ABCDE12345");
    await panel.settle();

    expect(panel.world.nats.requestsTo(_bindSubject), hasLength(1));
    expect(panel.shows("Service 1 is now part of this organization"), isTrue);

    await panel.tapOn(panel.labeled("Show servers").first);

    expect(panel.services.cards, hasLength(1));
  });

  testWidgets("the first step opens the page to download Typewriter from", (
    tester,
  ) async {
    tester.reduceMotion();
    final opened = <Object?>[];
    const pages = MethodChannel("plugins.flutter.io/url_launcher");
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(pages, (
      call,
    ) async {
      if (call.method == "launch") {
        opened.add((call.arguments as Map<Object?, Object?>)["url"]);
      }
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pages,
        null,
      ),
    );
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);

    await panel.tapOn(panel.labeled("Modrinth").first);

    expect(opened, ["https://modrinth.com/plugin/typewriter"]);
  });

  testWidgets("a token is found in the line the console prints", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);

    await panel.tapOn(find.text("Enter the token"));
    await panel.field(_token).type("Registration Token: ABCDE12345");
    await panel.settle();

    expect(panel.world.nats.requestsTo(_bindSubject), hasLength(1));
  });

  testWidgets("half a token is never sent, and saying so moves nothing", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada, organization: acme), servicesService()],
      settle: false,
      motion: true,
    );
    Future<void> passes() async {
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final step = find.text("Enter the token");
    await tester.eventually(() => expect(step, findsOneWidget));
    await tester.tap(step);
    await passes();
    await tester.enterText(find.byType(EditableText), "abcde");
    await passes();
    final connect = panel.labeled("Connect").first;
    final place = tester.getRect(connect);

    await tester.tap(connect);
    await passes();

    expect(panel.world.nats.requestsTo(_bindSubject), isEmpty);
    expect(panel.shows("Enter all 10 characters."), isTrue);
    expect(tester.getRect(connect), place);
  });

  testWidgets("an organization with servers connects another one", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(services: [_discord]),
    ]);
    expect(panel.shows("Enter the token"), isFalse);

    await panel.tapOn(panel.labeled("Connect a server").first);
    await panel.settle();
    await panel.tapOn(find.text("Enter the token"));
    await panel.field(_token).type("ABCDE12345");
    await panel.settle();
    await panel.tapOn(panel.labeled("Show servers").first);
    await panel.settle();

    expect(panel.shows("Service 1 is now part of this organization"), isFalse);
    expect(panel.services.cards, hasLength(2));
  });

  testWidgets("the typewriter goes along with every step", (tester) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(),
    ]);
    expect(_doing(tester), TypewriterAct.pointingDown);

    await panel.tapOn(find.text("Enter the token"));
    await panel.settle();
    expect(_doing(tester), TypewriterAct.coveringEyes);

    await panel.field(_token).type("ABCDE12345");
    await panel.settle();
    expect(_doing(tester), TypewriterAct.celebrating);
  });

  testWidgets("the typewriter looks for the token until the console has it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada, organization: acme), servicesService()],
      settle: false,
      motion: true,
    );
    final added = panel.labeled("I added the plugin");
    await tester.eventually(() => expect(added, findsWidgets));

    await tester.tap(added.first);
    await tester.pump();
    expect(_doing(tester), TypewriterAct.searching);

    Future<void> does(TypewriterAct act) async {
      for (var passed = 0; passed < 100 && _doing(tester) != act; passed++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(_doing(tester), act);
    }

    await does(TypewriterAct.found);
    await does(TypewriterAct.pointingDown);
  });

  testWidgets("the typewriter shows that a token did not work, and looks away "
      "from the next one", (tester) async {
    tester.reduceMotion();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      servicesService(commandFailure: StateError("The service is away")),
    ]);
    await panel.tapOn(find.text("Enter the token"));

    await panel.field(_token).type("ABCDE12345");
    await panel.settle();
    expect(_doing(tester), TypewriterAct.failed);

    await panel.field(_token).type("ABCDE");
    await panel.settle();
    expect(_doing(tester), TypewriterAct.coveringEyes);
  });
}

TypewriterAct _doing(WidgetTester tester) =>
    tester.widget<TypewriterCharacter>(find.byType(TypewriterCharacter)).doing;
