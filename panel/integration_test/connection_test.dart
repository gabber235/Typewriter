import "support/remote_session.dart";
import "support/scenarios.dart";
import "support/stack.dart" as stack;

void main() {
  faultScenario(
    "CONN-1",
    "a dropped link tells that the connection is lost, and saved work is intact once it returns",
    Demonstrates.edgeCase,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.create("Book", "Before the drop");
      final book = panel.openResource;
      await (await remoteSession("ada"))
          .expectSaved(book, ["title"], "Before the drop");

      await stack.natsLink(enabled: false);
      await panel.expectVisible("Connection lost, trying again");
      await panel.capture("connection-lost");

      await stack.natsLink(enabled: true);
      await panel.expectHidden("Connection lost, trying again");
      // Takes the place of the page when the link stays away for long.
      await panel.expectHidden("Typewriter can't be reached");
      expect(await panel.fieldValue("Title"), "Before the drop");
      await panel.type("Title", "After the drop");
      await panel.capture("edited-after-drop");
      // A session opened after the drop, so its own reconnect cannot hide or
      // fake the save.
      await (await remoteSession("ada"))
          .expectSaved(book, ["title"], "After the drop");
      await panel.capture("editing-resumed");
    },
  );

  faultScenario(
    "CONN-1.E1",
    "a Realm that goes away pauses editing, and editing resumes with the work intact once it returns",
    Demonstrates.edgeCase,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.create("Book", "Before the outage");
      final book = panel.openResource;

      await stack.realmLink(enabled: false);
      await panel.expectVisible(
        "Realm connection lost",
        within: stack.hostPatience,
      );
      await panel.capture("realm-connection-lost");

      await stack.realmLink(enabled: true);
      await panel.expectHidden(
        "Realm connection lost",
        within: stack.hostPatience,
      );
      expect(await panel.fieldValue("Title"), "Before the outage");
      await panel.type("Title", "After the outage");
      await panel.capture("edited-after-outage");
      await (await remoteSession("ada"))
          .expectSaved(book, ["title"], "After the outage");
      await panel.capture("realm-resumed");
    },
  );
}
