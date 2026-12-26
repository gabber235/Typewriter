/// A second user acting while the scenario's panel stays open: the same panel
/// code on its own session and broker connection, without a screen.
///
/// A scenario that needs something to change under the user's eyes, such as
/// their membership being removed, has the other person act here, so the
/// panel on screen learns of it the way it would from another machine.
library;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart"
    show AuthoringFieldEdits, authoredFieldLocation;

import "panel.dart";
import "stack.dart" as stack;
import "wait.dart";

/// The fixture user [username] signed in on a session of their own, until
/// the scenario ends.
Future<RemoteSession> remoteSession(String username) async {
  final session = RemoteSession._(username);
  addTearDown(session.close);
  await session._signIn();
  return session;
}

/// One headless session; see [remoteSession].
final class RemoteSession {
  RemoteSession._(this.username);

  final String username;
  final _store = OidcMemoryStore();
  ProviderContainer? _container;
  AuthoringScope? _followed;

  Future<void> _signIn() async {
    final user = stack.user(username);
    final container = _open(organization: null);
    final manager = await container.read(authProvider.future);
    if (manager == null) throw StateError("the panel has no session client");
    await manager.loginPassword(
      username: user.username,
      password: user.password,
    );
    container.invalidate(authProvider);
  }

  /// A container scoped to [organization], the way the panel is while that
  /// organization's pages are open.
  ProviderContainer _open({
    required skir.RecordId? organization,
    skir.RecordId? realm,
  }) {
    _container?.dispose();
    _followed = null;
    final container = ProviderContainer(
      retry: panelRetry,
      overrides: [
        ...appOverrides(),
        oidcStoreProvider.overrideWithValue(_store),
        organizationIdProvider.overrideWithValue(organization),
        realmIdProvider.overrideWithValue(realm),
      ],
    );
    return _container = container;
  }

  /// Removes the member [member] from the organization [organization], both
  /// by the names the panel shows, as the members page does.
  Future<void> removeMember(String organization, String member) async {
    final (scoped, id) = await _openOrganization(organization);
    final members = await _watch(scoped, organizationMembersProvider.future);
    final removed = members.firstWhere(
      (candidate) => candidate.name == member,
      orElse: () => throw TestFailure("$organization has no member $member"),
    );
    // Held while the commands run, as a screen holding the repository does;
    // a bare read lets it dispose at the first await.
    final commands = scoped
        .listen(membershipResourceRepositoryProvider(id), (_, _) {})
        .read();
    final work = scoped.read(localWorkControllerProvider);
    (await work.execute(commands.remove(removed.userId))).requireAccepted();
  }

  /// Takes [organization], by the name the panel shows, back to its fixture:
  /// only [members] belong to it, nobody asks to join it, no join code is out,
  /// and its realms are online with nothing authored or published.
  Future<void> restore(
    String organization, {
    required Set<String> members,
  }) async {
    final (scoped, id) = await _openOrganization(organization);
    // Held while the commands run, as a screen holding the repository does;
    // a bare read lets it dispose at the first await.
    final commands = scoped
        .listen(membershipResourceRepositoryProvider(id), (_, _) {})
        .read();
    final work = scoped.read(localWorkControllerProvider);
    final joined = await _watch(scoped, organizationMembersProvider.future);
    for (final member in joined) {
      if (members.contains(member.name)) continue;
      (await work.execute(commands.remove(member.userId))).requireAccepted();
    }
    final requests = await _watch(
      scoped,
      organizationJoinRequestsProvider.future,
    );
    for (final request in requests) {
      (await work.execute(commands.decline(request.requestId)))
          .requireAccepted();
    }
    final codes = await _watch(scoped, organizationJoinCodesProvider.future);
    for (final code in codes) {
      (await work.execute(commands.revoke(code.code))).requireAccepted();
    }
    for (final realm in await _watch(scoped, realmsProvider.future)) {
      await _clear(AuthoringScope(organizationId: id, realmId: realm.realmId));
    }
  }

  /// Deletes everything users authored in the realm of [scope] and publishes that.
  Future<void> _clear(AuthoringScope scope) async {
    final container = await _openRealm(scope);
    container.listen(realmConnectionProvider, (_, _) {});
    await until(
      "the realm is online",
      () =>
          container.read(realmConnectionProvider).value ==
          RealmConnectionState.online,
      within: stack.hostPatience,
      shows: () => container.read(realmConnectionProvider),
    );
    final document = container.read(realmEditingProvider(scope)).document;
    // The realm's root and sections come with it, and no user can delete them.
    final authored = [
      for (final entry in document.entries.values)
        if (!document.catalog.isRealmRoot(entry.content.configuration) &&
            !document.catalog.isRealmSection(entry.content.configuration))
          entry.id,
    ];
    if (authored.isNotEmpty) {
      await _save(scope, "Clear the realm", (edit) {
        for (final resource in authored) {
          // Deleting a resource takes what it owns along.
          if (edit.resource(resource) != null) edit.delete(resource);
        }
      });
    }
    // Watched only now: the Realm answers a new watch from what is saved, while
    // an older one could still show the review from before the deletion.
    final publication = realmPublicationProvider(
      scope.organizationId,
      scope.realmId,
    );
    container.listen(publication, (_, _) {});
    await until("the empty realm is published", () async {
      switch (container.read(publication).value) {
        case EmptyRealmPublication() || CurrentRealmPublication():
          return true;
        case ReadyRealmPublication(:final command):
          await command.invoke();
        case _:
      }
      return false;
    }, shows: () => container.read(publication));
  }

  /// Opens the realm holding [target] in this session, as having it on
  /// screen does, so a later [write] needs no setup.
  Future<void> follow(OpenResource target) => _openRealm(target.scope);

  /// This session with the realm of [scope] open and read, opened now unless it
  /// is already.
  Future<ProviderContainer> _openRealm(AuthoringScope scope) async {
    if (_container case final open? when _followed == scope) return open;
    final container = _open(
      organization: scope.organizationId,
      realm: scope.realmId,
    );
    _followed = scope;
    await container.read(authProvider.future);
    container.listen(workingAuthoringDocumentProvider(scope), (_, _) {});
    await until(
      "$username's session reads the realm",
      () => container.read(workingAuthoringDocumentProvider(scope)).hasValue,
    );
    return container;
  }

  /// Waits until this session reads [text] at [fields] of [target], the
  /// saved value every other user sees.
  Future<void> expectSaved(
    OpenResource target,
    List<String> fields,
    String text,
  ) async {
    final container = await _openRealm(target.scope);
    String? saved() {
      final document = container
          .read(workingAuthoringDocumentProvider(target.scope))
          .value;
      final read = document?.read(
        authoredFieldLocation(target.resource, fields),
      );
      return switch (read) {
        PortablePathValue(
          value: skir.DataValue_stringValueWrapper(:final value),
        ) =>
          value,
        _ => null,
      };
    }

    await until(
      "$username reads \"$text\" at ${fields.join(".")}; it reads "
      "\"${saved()}\"",
      () => saved() == text,
    );
  }

  /// Sets the text at [fields] of [target] to [text] and saves it, as this
  /// user typing it on their own panel does.
  Future<void> write(OpenResource target, List<String> fields, String text) =>
      _save(
        target.scope,
        "Set ${fields.join(".")}",
        (edit) => edit.setFieldPayload(
          resource: target.resource,
          fields: fields,
          payload: skir.DataValue.wrapStringValue(text),
        ),
      );

  /// Makes the edit [apply] in the realm of [scope] and waits until it is saved.
  Future<void> _save(
    AuthoringScope scope,
    String label,
    void Function(AuthoringEdit edit) apply,
  ) async {
    final container = await _openRealm(scope);
    final editing = container.read(realmEditingProvider(scope));
    final staged = editing.edit(
      label: label,
      policy: EditorCommitPolicy.applyResource,
      apply: apply,
    );
    if (staged is! EditStaged) {
      throw TestFailure("$username could not stage \"$label\": $staged");
    }
    await editing.workspace.save(staged.group);
    await until(
      "$username's \"$label\" is saved",
      () => !editing.hasPendingWork,
    );
  }

  /// A container scoped to the organization the panel shows as
  /// [organization], with the session loaded, and that organization's id.
  Future<(ProviderContainer, skir.RecordId)> _openOrganization(
    String organization,
  ) async {
    final unscoped = _open(organization: null);
    await unscoped.read(authProvider.future);
    final organizations = await _watch(unscoped, organizationsProvider.future);
    final target = organizations.firstWhere(
      // The panel shows a name formatted for reading, such as "Acme" for
      // the stored "acme".
      (candidate) => candidate.name.formatted == organization,
      orElse: () =>
          throw TestFailure("$username sees no organization $organization"),
    );
    final scoped = _open(organization: target.organizationId);
    // The user loaded, so repositories read next live on the session that
    // carries them, not on one replaced once the user arrives.
    await scoped.read(userIdProvider.future);
    return (scoped, target.organizationId);
  }

  /// Reads [provider] while listening, as a screen showing it does, so a
  /// provider that disposes without listeners settles first.
  Future<T> _watch<T>(
    ProviderContainer container,
    ProviderListenable<Future<T>> provider,
  ) => container.listen(provider, (_, _) {}).read();

  /// Ends the session, as closing that user's panel does.
  void close() {
    _container?.dispose();
    _container = null;
  }
}
