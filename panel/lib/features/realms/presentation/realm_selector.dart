import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the user switch the organization workspace to another realm.
///
/// The topology provider supplies the selectable projection and the route remains
/// the selection authority. Choosing an item navigates first, so all dependent
/// providers observe the new Realm. Application retained work may keep the old
/// authoring driver alive until its journal and submissions are settled.
class RealmSelector extends HookConsumerWidget {
  const RealmSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final realmsAsync = ref.watch(realmsProvider);
    final selectedRealmAsync = ref.watch(selectedRealmProvider);

    return SelectorPopup<skir.RealmInstance>(
      choices: realmsAsync,
      selected: selectedRealmAsync,
      name: "realms",
      face: (selected) => SelectorFace(
        label: selected?.ownerHost.name.formatted ?? "Select Realm",
        empty: selected == null,
        icon: selected == null
            ? const Icon(Icons.cloud_outlined)
            : _RealmMark(realm: selected),
      ),
      contentBuilder: (realms, selected, onDismiss) => _RealmMenuContent(
        realms: realms,
        selectedRealm: selected,
        onDismiss: onDismiss,
      ),
    );
  }
}

/// Whether a realm answers, as a dot.
class _RealmMark extends ConsumerWidget {
  const _RealmMark({required this.realm});

  final skir.RealmInstance realm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answers =
        realm.state.status == skir.ChildRuntimeStatus.active &&
        ref.watch(hostConnectedProvider(realm.ownerHost.id));
    return SizedBox.square(
      dimension: 18,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: answers
                ? context.colors.online
                : context.colors.online.withValues(alpha: 0),
            border: Border.all(
              width: 2,
              color: answers
                  ? context.colors.online
                  : context.colors.contentSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Searchable menu body for the current topology projection.
class _RealmMenuContent extends ConsumerWidget {
  const _RealmMenuContent({
    required this.realms,
    required this.selectedRealm,
    required this.onDismiss,
  });

  final List<skir.RealmInstance> realms;
  final skir.RealmInstance? selectedRealm;
  final void Function(skir.RealmInstance) onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ChoiceMenu(
    searchHint: "Search realms",
    width: 400,
    emptyMessage: "There are no realms yet",
    sections: [
      ChoiceMenuSection(
        entries: [
          for (final realm in realms)
            ChoiceMenuEntry(
              label: realm.ownerHost.name.formatted,
              icon: Icon(Icons.cloud, color: realmServiceRoleColor),
              // As wide as most of them, so their marks stand in one column.
              detail: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 140),
                child: ConnectionIndicator(
                  isOnline:
                      realm.state.status == skir.ChildRuntimeStatus.active &&
                      ref.watch(hostConnectedProvider(realm.ownerHost.id)),
                  lastSeen: realm.state.updatedAt,
                ),
              ),
              checked: realm.realmId == selectedRealm?.realmId,
              onSelected: () => _open(context, ref, realm),
            ),
        ],
      ),
    ],
  );

  void _open(BuildContext context, WidgetRef ref, skir.RealmInstance realm) {
    final organization = ref.read(organizationIdProvider);
    if (organization == null) return;
    context.router.navigate(
      OrganizationRoute(
        organizationId: organization.id,
        children: [RealmRoute(realmId: realm.realmId.id)],
      ),
    );
    onDismiss(realm);
  }
}
