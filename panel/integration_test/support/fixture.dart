/// The state every scenario starts from, whatever ran before it.
///
/// One stack serves every scenario of a run and its reruns, since starting
/// another takes minutes. So the runner takes the stack back to its fixture
/// before each scenario instead of trusting the one before it to clean up: a
/// scenario that failed halfway leaves the next one nothing.
///
/// An organization a scenario founded stays, since the product cannot delete
/// one. A scenario that founds one names it uniquely, and none may count on a
/// user having no organization.
library;

import "package:typewriter_panel/typewriter_panel.dart";

import "panel.dart";
import "remote_session.dart";
import "stack.dart" as stack;

/// What the panel had stored on this machine when the run started. A desktop
/// panel shares its storage with the developer's own, so it is put back rather
/// than cleared.
final Map<String, String> _stored = {
  for (final key in [
    for (var index = 0; index < localStorage.length; index++)
      ?localStorage.key(index),
  ])
    key: localStorage.getItem(key) ?? "",
};

/// Takes the panel's local storage back to what it held when the run started.
Future<void> restoreStorage() async {
  await platform;
  final stored = _stored;
  localStorage.clear();
  stored.forEach(localStorage.setItem);
}

/// Takes the stack and the panel's local storage back to the fixture: healthy
/// links, and in each of its organizations only its own members, no join
/// requests or codes, and an online realm with nothing authored and nothing
/// left to publish.
Future<void> restoreFixture() async {
  await restoreStorage();
  await stack.resetFaults();
  final organizations = {for (final user in stack.users) ...user.organizations};
  for (final organization in organizations) {
    final members = {
      for (final user in stack.users)
        if (user.organizations.contains(organization)) user.username,
    };
    final owner = await remoteSession(members.first);
    await owner.restore(organization.formatted, members: members);
    owner.close();
  }
}
