import "package:flutter_test/flutter_test.dart";
import "package:http/testing.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The renewal runs on the real client of the identity provider; only what
/// that client asks over HTTP is answered here.
void main() {
  _renewalTest("a start with an ended access token renews it", (world) async {
    await world.signedIn(ada);
    world.pass(const Duration(hours: 2));

    final panel = world.open();
    expect(await panel.read(userIdProvider.future), ada.id);
    expect(await world.accessToken(panel), "access-2");
  });

  for (final days in [1, 20]) {
    _renewalTest(
      "a start after $days days that cannot renew keeps the sign in",
      (world) async {
        await world.signedIn(ada);
        world.pass(Duration(days: days));
        world.provider.reachable = false;

        final panel = world.open();
        final failure = await panel
            .read(authSessionProvider.future)
            .then<Object?>((_) => null, onError: (Object error) => error);
        expect(
          ConnectionProblem.ofStartup(StartupStep.session, failure!).cause,
          ConnectionCause.signInUnavailable,
        );

        world.provider.reachable = true;
        panel.invalidate(authProvider);
        expect(await panel.read(userIdProvider.future), ada.id);
      },
    );
  }

  _renewalTest("a start the provider refuses to renew is signed out", (
    world,
  ) async {
    await world.signedIn(ada);
    world.pass(const Duration(hours: 2));
    world.provider.revokeEverything();

    expect(await world.open().read(isAuthenticatedProvider.future), isFalse);
  });

  _renewalTest("a second tab renews from what the first tab saved", (
    world,
  ) async {
    await world.signedIn(ada);
    final first = world.open();
    final second = world.open();
    await first.read(authProvider.future);
    await second.read(authProvider.future);

    world.pass(const Duration(hours: 2));
    for (final tab in [first, second, first]) {
      expect(await world.accessToken(tab), isNotNull);
      world.pass(const Duration(hours: 2));
    }
  });

  _renewalTest("tabs that start together both keep the sign in", (world) async {
    await world.signedIn(ada);
    world.pass(const Duration(hours: 2));

    final keys = world.provider.holdKeys();
    final slow = world.open();
    await world.provider.keysAsked;
    final quick = world.open();
    expect(await quick.read(userIdProvider.future), ada.id);

    keys.complete();
    expect(await slow.read(userIdProvider.future), ada.id);
    for (final tab in [slow, quick]) {
      world.pass(const Duration(hours: 2));
      expect(await world.accessToken(tab), isNotNull);
    }
  });

  for (final (name, change) in [
    ("signed out", (_World world) => world.signedOut()),
    ("signed in as somebody else", (_World world) => world.signedIn(grace)),
  ]) {
    _renewalTest("a tab left open ends its sign in once another tab $name", (
      world,
    ) async {
      await world.signedIn(ada);
      final panel = world.open();
      await panel.read(authProvider.future);
      await change(world);
      final saved = await world.saved;

      world.pass(const Duration(hours: 2));
      await expectLater(
        world.accessToken(panel),
        throwsA(isA<OidcInteractionRequiredException>()),
      );
      expect(world.provider.renewals, 0);
      expect(await world.saved, saved);
    });
  }

  _renewalTest("signing out during a renewal stays signed out", (world) async {
    await world.signedIn(ada);
    final panel = world.open();
    await panel.read(authProvider.future);
    world.pass(const Duration(hours: 2));

    final answer = world.provider.holdAnswer();
    final renewed = world.accessToken(panel);
    await world.provider.asked;
    await panel.read(authProvider.notifier).signOut();
    expect(await panel.read(isAuthenticatedProvider.future), isFalse);

    answer.complete();
    expect(await renewed, isNull);
    expect(await world.saved, isNull);
  });
}

void _renewalTest(String name, Future<void> Function(_World world) body) =>
    test(name, () {
      final world = _World();
      return withClock(
        Clock(() => world.now),
        () => runWithClient(
          () => body(world),
          () => MockClient(world.provider.answer),
        ),
      );
    });

/// Panels that share one saved sign in, the way the tabs of a browser do.
final class _World {
  final store = OidcMemoryStore();
  late final provider = _IdentityProvider();
  DateTime now = DateTime.now();

  void pass(Duration time) => now = now.add(time);

  ProviderContainer open() {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        oidcStoreProvider.overrideWithValue(store),
        panelTelemetryProvider.overrideWithValue(
          const AsyncData(FakeTelemetry({})),
        ),
        providerSessionEndProvider.overrideWithValue((_) async {}),
      ],
    );
    addTearDown(container.dispose);
    container.listen(authSessionProvider, (_, _) {}, onError: (_, _) {});
    return container;
  }

  Future<String?> accessToken(ProviderContainer panel) =>
      panel.read(authProvider.notifier).accessToken();

  /// Saves the sign in of [user] and what the panel remembers of the identity
  /// provider after it.
  Future<void> signedIn(PanelUser user) async {
    await store.setMany(
      OidcStoreNamespace.secureTokens,
      values: {
        OidcConstants_Store.currentToken: jsonEncode(
          OidcToken.fromResponse(
            OidcTokenResponse.fromJson(provider.issue(user)),
            sessionState: null,
          ).toJson(),
        ),
      },
    );
    final panel = open();
    await panel.read(authProvider.future);
    panel.dispose();
  }

  Future<void> signedOut() => store.removeMany(
    OidcStoreNamespace.secureTokens,
    keys: {OidcConstants_Store.currentToken},
  );

  Future<String?> get saved => store.get(
    OidcStoreNamespace.secureTokens,
    key: OidcConstants_Store.currentToken,
  );
}

/// An identity provider that replaces the refresh token at every renewal.
///
/// The one it replaced last still works for a moment, for tabs that renew at
/// the same time. One that comes back later ends every sign in.
final class _IdentityProvider {
  static final _key = JsonWebKey.generate("ES256");
  static const _issuer =
      "https://auth.typewritermc.com/application/o/typewriter-panel/";

  bool reachable = true;
  int renewals = 0;
  int _issued = 0;
  final _accepted = <String, PanelUser>{};
  ({String token, PanelUser user, DateTime at})? _replaced;
  final _asked = Completer<void>();
  Completer<void>? _held;
  final _keysAsked = Completer<void>();
  Completer<void>? _heldKeys;

  Future<void> get asked => _asked.future;

  Completer<void> holdAnswer() => _held = Completer<void>();

  Future<void> get keysAsked => _keysAsked.future;

  /// Keeps the next one that asks for the keys waiting.
  Completer<void> holdKeys() => _heldKeys = Completer<void>();

  void revokeEverything() {
    _accepted.clear();
    _replaced = null;
  }

  Map<String, dynamic> issue(PanelUser user) {
    final number = ++_issued;
    _accepted["refresh-$number"] = user;
    final seconds = clock.now().millisecondsSinceEpoch ~/ 1000;
    final idToken =
        (JsonWebSignatureBuilder()
              ..jsonContent = {
                "iss": _issuer,
                "aud": AppConfig.auth.clientId,
                "sub": user.id,
                "name": user.name,
                "iat": seconds,
                "exp": seconds + const Duration(days: 300).inSeconds,
              }
              ..addRecipient(_key, algorithm: "ES256"))
            .build()
            .toCompactSerialization();
    return {
      "access_token": "access-$number",
      "refresh_token": "refresh-$number",
      "token_type": "Bearer",
      "expires_in": const Duration(hours: 1).inSeconds,
      "id_token": idToken,
    };
  }

  Future<Response> answer(Request request) async {
    if (!reachable) throw ClientException("Nothing answers", request.url);
    return switch (request.url.pathSegments.last) {
      "token" => await _renew(request),
      "keys" => await _keys(),
      _ => _json({
        "issuer": _issuer,
        "authorization_endpoint": "${_issuer}authorize",
        "token_endpoint": "${_issuer}token",
        "jwks_uri": "${_issuer}keys",
        "response_types_supported": ["code"],
        "subject_types_supported": ["public"],
        "id_token_signing_alg_values_supported": ["ES256"],
      }),
    };
  }

  Future<Response> _keys() async {
    if (_heldKeys case final held?) {
      _heldKeys = null;
      _keysAsked.complete();
      await held.future;
    }
    return _json({
      "keys": [_publicKey],
    });
  }

  Future<Response> _renew(Request request) async {
    renewals++;
    if (!_asked.isCompleted) _asked.complete();
    final user = _redeem(request.bodyFields["refresh_token"]!);
    if (user == null) {
      revokeEverything();
      return _json({"error": "invalid_grant"}, status: 400);
    }
    final issued = issue(user);
    await _held?.future;
    return _json(issued);
  }

  PanelUser? _redeem(String token) {
    final user = _accepted.remove(token);
    if (user != null) {
      _replaced = (token: token, user: user, at: clock.now());
      return user;
    }
    final replaced = _replaced;
    if (replaced == null || replaced.token != token) return null;
    final age = clock.now().difference(replaced.at);
    return age < const Duration(seconds: 30) ? replaced.user : null;
  }

  Map<String, dynamic> get _publicKey => {
    for (final MapEntry(:key, :value) in _key.toJson().entries)
      if (key != "d") key: value,
  };

  Response _json(Map<String, dynamic> body, {int status = 200}) => Response(
    jsonEncode(body),
    status,
    headers: {"content-type": "application/json"},
  );
}
