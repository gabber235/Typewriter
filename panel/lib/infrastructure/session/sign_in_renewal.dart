import "package:typewriter_panel/typewriter_panel.dart";

/// Renews a sign in that every tab of a browser shares.
///
/// The identity provider replaces the refresh token at every renewal. One that
/// comes back later than a moment after that looks stolen, and ends the sign in
/// everywhere. So a renewal starts from the token that was saved last, by
/// whichever tab, and never from the one this panel remembers.
final class SignInRenewal {
  SignInRenewal({required this._store, required this._currentUser});

  final OidcStore _store;
  final OidcUser? Function() _currentUser;

  /// Why the last renewal got no answer, or null when it got one.
  ({Object error, StackTrace stackTrace})? _unanswered;

  /// What the client of the identity provider runs around each renewal.
  late final hooks = OidcUserManagerHooks(
    token: OidcHook(modifyRequest: _fromSaved, modifyExecution: _renew),
  );

  /// Whether the saved sign in goes when a start cannot use it. It stays when
  /// nobody answered, since it may still be good. Null leaves it to the client.
  bool? removesSaved(OidcUser user, List<Exception> errors) =>
      _unanswered == null ? null : false;

  /// Starts [manager] with the saved sign in.
  ///
  /// Fails when that sign in had to be renewed and nobody answered. The client
  /// itself would call that signed out.
  Future<void> start(OidcUserManager manager) async {
    await manager.init();
    if (manager.currentUser != null) return;
    if (_unanswered case (:final error, :final stackTrace)?) {
      throw OidcException(
        "The saved sign in could not be renewed",
        kind: OidcTokenRefreshFailureKind.transient,
        internalException: error,
        internalStackTrace: stackTrace,
      );
    }
  }

  Future<OidcTokenHookRequest> _fromSaved(OidcTokenHookRequest hook) async {
    final remembered = hook.request.refreshToken;
    if (remembered == null) return hook;
    final saved = await _saved();
    if (saved?.refreshToken == remembered) return hook;
    if (saved == null || !await _isCurrentUser(saved)) {
      throw const OidcException.serverError(
        message: "Another tab signed out or signed in as somebody else",
        errorResponse: OidcErrorResponse(src: {}, error: "invalid_grant"),
      );
    }
    hook.request.refreshToken = saved.refreshToken;
    return hook;
  }

  Future<OidcToken?> _saved() async {
    final saved = await _store.get(
      OidcStoreNamespace.secureTokens,
      key: OidcConstants_Store.currentToken,
    );
    if (saved == null) return null;
    return OidcToken.fromJson(jsonDecode(saved) as Map<String, dynamic>);
  }

  Future<bool> _isCurrentUser(OidcToken saved) async {
    final user = _currentUser();
    // A start takes whoever is saved.
    if (user == null) return true;
    final owner = await OidcUser.fromIdToken(token: saved);
    return owner.claims.subject == user.claims.subject;
  }

  Future<OidcTokenResponse> _renew(
    OidcTokenHookRequest hook,
    OidcHookExecution<OidcTokenHookRequest, OidcTokenResponse> ask,
  ) async {
    _unanswered = null;
    try {
      return await ask(hook);
    } on Object catch (error, stackTrace) {
      final failure = OidcTokenRefreshFailedEvent.fromError(
        error: error,
        source: OidcTokenRefreshSource.manual,
        willRetry: false,
      );
      if (failure.kind == OidcTokenRefreshFailureKind.transient) {
        _unanswered = (error: error, stackTrace: stackTrace);
      }
      rethrow;
    }
  }
}
