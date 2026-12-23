import "support/scenarios.dart";

void main() {
  scenario(
    "PUB-1",
    "publishing valid content reports everything published",
    Demonstrates.happyPath,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.createBookWithPage("Ready", page: "Ready Chapter");
      await panel.press("Realm inbox");
      await panel.expectVisible("Ready Chapter");
      await panel.expectVisible("Added");
      await panel.press("Close");
      await panel.publishRealm(ownPage: "Ready Chapter");
      await panel.capture("published");
    },
  );

  scenario(
    "PUB-1.E1",
    "publishing broken content is blocked and names the problem",
    Demonstrates.edgeCase,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "Realm");
      await panel.createBookWithPage("Broken", page: "Broken Chapter");
      await panel.search("Broken", choose: "Broken");
      await panel.submit("Title", "");
      await panel.press("Realm inbox");
      await panel.expectVisible("Publish blocked");
      await panel.expectVisible("Text must not be blank");
      // Only the inbox says this, while the inspector names the problem too.
      await panel.expectVisible("Blocks publication");
      await panel.capture("publish-blocked");
    },
  );
}
