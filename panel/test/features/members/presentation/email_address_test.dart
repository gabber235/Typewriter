import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const email = "grace@example.com";

  for (final (place, size) in const [
    ("a table", Size(1400, 900)),
    ("cards", Size(700, 900)),
    ("a phone", Size(390, 844)),
  ]) {
    for (final (what, route) in const [
      ("a member", MemberListRoute()),
      ("a join request", JoinRequestsRoute()),
    ]) {
      testWidgets("the email address of $what stays covered in $place", (
        tester,
      ) async {
        await tester.pumpPanel([
          window(size),
          signedIn(ada, organization: acme),
          membership(
            members: [member("Grace", email: email)],
            joinRequests: [joinRequest("grace", name: "Grace", email: email)],
          ),
        ], at: membersPage(route));

        expect(find.text("Grace"), findsWidgets);
        expect(find.bySemanticsLabel(RegExp(email)), findsNothing);
        expect(find.bySemanticsLabel("email address, hidden"), findsOne);
      });
    }
  }
}
