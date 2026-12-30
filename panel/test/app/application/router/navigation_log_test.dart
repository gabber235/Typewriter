import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the navigation log leaves out the code of an invite", (
    tester,
  ) async {
    final printed = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message ?? "");
    try {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
      ], at: PanelLocation.route(InviteRoute(code: "s3cretcode")));
      await panel.open("/organization/acme/services");
      await panel.settle();
    } finally {
      debugPrint = print;
    }

    final navigation = printed.where(
      (it) => it.startsWith("NavigatorObserver"),
    );
    expect(navigation.join(), contains(InviteRoute.name));
    expect(navigation.join(), contains("organizationId: acme"));
    expect(printed.join(), isNot(contains("s3cretcode")));
  });
}
