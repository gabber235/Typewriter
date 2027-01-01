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
      await panel.press("See what changed");
      await panel.row("Ready Chapter").expectSays("New");
      await panel.dismiss();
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
      await panel.submit("Name", "");
      await panel.press("See what changed");
      await panel.expectVisible("Fix one problem to publish");
      await panel.expectVisible("Name: Must not be blank");
      // Only the changes say this, while the inspector names the problem too.
      await panel.expectVisible("Fix before you publish");
      await panel.capture("publish-blocked");
    },
  );
}
