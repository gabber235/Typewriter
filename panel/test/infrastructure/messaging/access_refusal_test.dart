import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("only refused permission and authentication refuse access", () {
    final refusals = {
      for (final kind in NatsFailureKind.values)
        if (isAccessRefusal(NatsClientException(kind: kind, message: "test")))
          kind,
    };

    expect(refusals, {
      NatsFailureKind.permission,
      NatsFailureKind.authentication,
    });
  });

  test("only a missing sign in or membership refuses access", () {
    expect(isAccessRefusal(ApiException.notAuthenticated()), isTrue);
    expect(isAccessRefusal(ApiException.userNotMemberError()), isTrue);
    expect(isAccessRefusal(ApiException.notFound("Realm")), isFalse);
    expect(isAccessRefusal(ApiException.internalServerError()), isFalse);
    expect(isAccessRefusal(StateError("The link dropped")), isFalse);
  });
}
