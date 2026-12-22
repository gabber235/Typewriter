import "support/remote_session.dart";
import "support/scenarios.dart";

void main() {
  scenario(
    "PUB-1",
    "publishing valid content reports everything published",
    Demonstrates.happyPath,
    (panel) async {
      final run = DateTime.now().millisecondsSinceEpoch;
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.createBookWithPage("Ready $run", page: "Ready Chapter $run");
      await panel.press("Realm inbox");
      await panel.expectVisible("Ready Chapter $run");
      await panel.expectVisible("Added");
      await panel.press("Close");
      await panel.publishRealm(ownPage: "Ready Chapter $run");
      await panel.capture("published");
    },
  );

  scenario(
    "PUB-1.E1",
    "publishing broken content is blocked and names the problem",
    Demonstrates.edgeCase,
    (panel) async {
      final run = DateTime.now().millisecondsSinceEpoch;
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.createBookWithPage(
        "Broken $run",
        page: "Broken Chapter $run",
      );
      await panel.search("Broken $run", choose: "Broken $run");
      // A broken book blocks every publication in the realm, so it goes away
      // even when this scenario fails partway.
      (await remoteSession("ada")).deleteAfterwards(panel.openResource);
      await panel.submit("Title", "");
      await panel.press("Realm inbox");
      // Read from the top, since a long inbox scrolls and its issues come first.
      await panel.expectVisible("Text must not be blank");
      // Only the inbox says this, while the inspector names the problem too.
      await panel.expectVisible("Blocks publication");
      await panel.expectVisible("Publish blocked");
      await panel.capture("publish-blocked");
    },
  );
}
