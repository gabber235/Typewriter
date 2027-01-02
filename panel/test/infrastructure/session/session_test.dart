import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test(
    "a signed in session scopes backend calls to the provider subject",
    () async {
      final container = testWorld([signedIn(ada)]).container;

      expect(await container.read(isAuthenticatedProvider.future), isTrue);
      expect(await container.read(userIdProvider.future), ada.id);
    },
  );

  test("a connection signs in with the renewed token and stays open", () async {
    final world = testWorld([signedIn(ada)]);
    // The panel listens for as long as somebody is signed in.
    world.container.listen(natsProvider, (_, _) {});
    final client = await world.container.read(natsProvider.future);
    final connection = world.nats.connection;
    expect(await connection.accessToken!(), "access-token-${ada.id}");

    world.session.renewedToken = "renewed";
    expect(await connection.accessToken!(), "renewed");
    expect(await world.container.read(natsProvider.future), same(client));

    await world.container.read(natsProvider.notifier).retry();
    expect(world.nats.connections, hasLength(2));
    expect(await world.nats.connection.accessToken!(), "renewed");
  });

  test("without a session nothing claims an identity", () async {
    final container = testWorld(const []).container;

    expect(await container.read(isAuthenticatedProvider.future), isFalse);
    expect(await container.read(userIdProvider.future), isNull);
    expect(await container.read(authSessionProvider.future), isNull);
  });
}
