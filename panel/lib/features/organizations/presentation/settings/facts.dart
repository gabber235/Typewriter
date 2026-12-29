part of "settings.dart";

/// What there is to know about the organization, on its desk.
class _Facts extends ConsumerWidget {
  const _Facts(this.organization);

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(organizationMembersProvider).value ?? const [];
    final services = ref.watch(canonicalServicesProvider).value ?? const [];
    final hosts =
        ref.watch(organizationTopologyProvider).value?.hosts ?? const [];
    final connections = ref.watch(serviceConnectionsProvider);
    final names = {
      for (final service in services) service.serviceId: service.displayName,
    };
    return OrganizationDesk(
      founded: organization.createdAt,
      size: ref.watch(organizationSizeProvider),
      people: [
        for (final member in members.sortedBy((it) => it.joinedAt))
          member.picture,
      ],
      services: [
        for (final service in services)
          DeskLamp(
            service.displayName,
            on: connections[service.serviceId] ?? false,
          ),
      ],
      hosts: [
        for (final host in hosts)
          DeskLamp(
            names[host.serviceId] ?? "Unnamed host",
            on: connections[host.serviceId] ?? false,
          ),
      ],
    );
  }
}

/// What somebody passes on when they ask for help.
class _SupportId extends StatelessWidget {
  const _SupportId(this.id);

  final String id;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(
        child: Text(
          "ID for support: $id",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.theme.textTheme.bodySmall?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
      ),
      Button.icon(
        label: "Copy the ID",
        icon: const Icon(Icons.copy_rounded),
        size: ButtonSize.small,
        onPressed: () async {
          final teller = Notices.of(context);
          await Clipboard.setData(ClipboardData(text: id));
          teller.done("Copied the ID");
        },
      ),
    ],
  );
}
