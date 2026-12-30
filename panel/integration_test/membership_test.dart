import "support/remote_session.dart";
import "support/scenarios.dart";

/// What the list of links says of the one [_invite] makes.
const _link = "Lets one person ask to join";

/// Makes an invite link that asks first and returns its code, which stays
/// covered until someone wants to see it.
Future<String> _invite(Panel panel) async {
  await panel.press("Invite people");
  await panel.press("Copy invite link");
  await panel.expectHidden("Whoever opens the link");
  await panel.expectVisible(_link);
  await panel.press("join code, hidden");
  return panel.read(RegExp(r"(?<=^join code )\S+(?=, shown$)"));
}

void main() {
  scenario(
    "JOIN-1",
    "a user joins with a code, the owner approves, and the user reaches the realm",
    Demonstrates.happyPath,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      final code = await _invite(panel);

      await panel.startElsewhere();
      await panel.signIn("alan");
      await panel.type("Invite link or code", code);
      await panel.press("Join");
      await panel.expectVisible("You asked Acme");

      await panel.startElsewhere();
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      await panel.press("alan");
      await panel.expectVisible("Let in as");
      await panel.expectVisible("writer");
      await panel.press("Let in");
      await panel.expectHidden("Want to join");

      await panel.startElsewhere();
      await panel.signIn("alan");
      await panel.open("Acme", "Realm");
      await panel.expectVisible("Every story starts with a book");
      await panel.capture("joined-realm");
    },
  );

  scenario(
    "JOIN-1.E1",
    "a declined request gives no access",
    Demonstrates.edgeCase,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      final acme = panel.address;
      final code = await _invite(panel);

      await panel.startElsewhere();
      await panel.signIn("grace");
      await panel.type("Invite link or code", code);
      await panel.press("Join");
      await panel.expectVisible("You asked Acme");

      await panel.startElsewhere();
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      await panel.press("grace");
      await panel.hold("Decline");
      await panel.expectHidden("grace");

      await panel.startElsewhere();
      await panel.signIn("grace");
      await panel.expectHidden("You asked Acme");
      await panel.expectHidden("Acme");
      await panel.visit(acme);
      await panel.expectVisible("You do not have access to this organization.");
      await panel.capture("declined");
    },
  );

  scenario(
    "JOIN-1.E2",
    "a revoked join code is refused",
    Demonstrates.edgeCase,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      final code = await _invite(panel);
      await panel.hold("Revoke");
      await panel.expectHidden(_link);

      await panel.startElsewhere();
      await panel.signIn("grace");
      await panel.type("Invite link or code", code);
      await panel.press("Join");
      await panel.expectVisible("This invite no longer works.");
      await panel.expectHidden("You asked Acme");
      await panel.capture("revoked-code-refused");
    },
  );

  scenario(
    "MEMBER-1",
    "a removed member loses the organization without signing out",
    Demonstrates.happyPath,
    (panel) async {
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      final code = await _invite(panel);

      await panel.startElsewhere();
      await panel.signIn("barbara");
      await panel.type("Invite link or code", code);
      await panel.press("Join");
      await panel.expectVisible("You asked Acme");

      await panel.startElsewhere();
      await panel.signIn("ada");
      await panel.open("Acme", "People");
      await panel.press("barbara");
      await panel.expectVisible("Let in as");
      await panel.expectVisible("writer");
      await panel.press("Let in");

      await panel.startElsewhere();
      await panel.signIn("barbara");
      await panel.open("Acme", "People");
      await panel.expectVisible("barbara");
      final owner = await remoteSession("ada");
      await owner.removeMember("Acme", "barbara");
      await panel.expectVisible(
        "You no longer have access to this organization.",
      );
      await panel.expectHidden("Acme");
      await panel.capture("membership-removed");
    },
  );
}
