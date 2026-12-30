part of "settings.dart";

/// Lets the founder delete the organization.
class DeleteOrganizationRow extends StatelessWidget {
  const DeleteOrganizationRow(this.organization, {super.key});

  final skir.Organization organization;

  @override
  Widget build(BuildContext context) => _LastingThing(
    icon: Icons.delete_outline_rounded,
    title: "Delete the organization",
    text: "Everyone loses it, and nobody can bring it back.",
    button: Button(
      label: "Delete",
      color: context.colors.contentDanger,
      onPressed: () => unawaited(
        showAdvancedDialog<void>(
          context: context,
          builder: (_) =>
              _LastingDialog(child: DeleteOrganizationCard(organization)),
        ),
      ),
    ),
  );
}

/// Says what is lost and asks for the name.
class DeleteOrganizationCard extends HookConsumerWidget {
  const DeleteOrganizationCard(this.organization, {super.key});

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(organizationSizeProvider);
    final typed = useTextEditingController();
    useListenable(typed);
    final spacing = context.spacing;
    final name = organization.name.toLowerCase();
    final sure = typed.text == name;

    // Losing the organization takes the panel to the others, and everything
    // that is open over the page goes along. The goodbye comes after that.
    Future<void> delete() => tellingFailures(context, (_) async {
      final router = ref.read(navigationRouterProvider);
      final root = PanelRoot.navigatorOf(context);
      await ProviderScope.containerOf(
        context,
        listen: false,
      ).deleteOrganization(organization.organizationId);
      await router.leaves("/organization/${organization.organizationId.id}");
      if (!root.mounted) return;
      await showAdvancedDialog<void>(
        context: root.context,
        builder: (_) => _LastingDialog(
          child: OrganizationGoodbye(organization.name.formatted),
        ),
      );
    }, unsure: "It is not sure that ${name.formatted} is deleted. Try again.");

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(
          height: 120,
          child: Center(
            child: TypewriterCharacter(doing: TypewriterAct.worried),
          ),
        ),
        SizedBox(height: spacing.space3),
        Text(
          "Delete ${name.formatted}?",
          style: context.theme.textTheme.titleLarge,
        ),
        SizedBox(height: spacing.space3),
        for (final (icon, loss) in _losses(size)) ...[
          _Loss(icon: icon, text: loss),
          SizedBox(height: spacing.space2),
        ],
        SizedBox(height: spacing.space3),
        EditorTextField(
          controller: typed,
          autofocus: true,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name of the organization",
          semanticHint: "Type $name to delete it",
          look: FieldLook(hint: name, help: "Type $name to delete it."),
        ),
        SizedBox(height: spacing.space4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: spacing.space2,
          children: [
            Button(
              label: "Cancel",
              strength: ButtonStrength.plain,
              onPressed: () => Navigator.of(context).pop(),
            ),
            Button(
              label: "Delete",
              busyLabel: "Deleting",
              strength: ButtonStrength.solid,
              color: context.colors.contentDanger,
              tooltip: sure ? null : "Type the name first",
              hold: ButtonHold.permanent(
                "${name.formatted} is gone for everyone.",
              ),
              onPressed: sure ? delete : null,
            ),
          ],
        ),
      ],
    );
  }

  static List<(IconData, String)> _losses(OrganizationSize size) => [
    (
      Icons.group_outlined,
      switch (size.people) {
        null || 1 => "You lose access, and there is no way back.",
        2 => "You and 1 other person lose access.",
        final people => "You and ${people - 1} other people lose access.",
      },
    ),
    if (size.services case final services? when services > 0)
      (
        Icons.dns_outlined,
        "${countOf(services, "service")} disconnect${services == 1 ? "s" : ""}. "
            "Nothing on ${services == 1 ? "it" : "them"} is deleted.",
      ),
    if (size.realms case final realms? when realms > 0)
      (
        Icons.auto_stories_outlined,
        "${countOf(realms, "realm")} can no longer be opened here.",
      ),
    if (size.inviteLinks case final links? when links > 0)
      (
        Icons.link_rounded,
        "${countOf(links, "invite link")} stop${links == 1 ? "s" : ""} "
            "working.",
      ),
  ];
}

class _Loss extends StatelessWidget {
  const _Loss({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space3,
    children: [
      Icon(icon, size: 20, color: context.colors.contentSecondary),
      Expanded(child: Text(text, style: context.theme.textTheme.bodyMedium)),
    ],
  );
}

extension on NavigationRouter {
  /// Ends once the panel is no longer at [path] and shows where it went.
  Future<void> leaves(String path) async {
    if (currentPath.startsWith(path)) {
      final left = Completer<void>();
      void moved() {
        if (!left.isCompleted && !currentPath.startsWith(path)) left.complete();
      }

      addListener(moved);
      await left.future;
      removeListener(moved);
    }
    await WidgetsBinding.instance.endOfFrame;
  }
}

/// What the founder sees once the organization is gone.
class OrganizationGoodbye extends StatelessWidget {
  const OrganizationGoodbye(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(
        height: 160,
        child: Center(
          child: TypewriterCharacter(doing: TypewriterAct.sayingGoodbye),
        ),
      ),
      SizedBox(height: context.spacing.space4),
      Text(
        "Goodbye, $name",
        textAlign: TextAlign.center,
        style: context.theme.textTheme.titleLarge,
      ),
      SizedBox(height: context.spacing.space2),
      Text(
        "It is deleted, and everyone in it is told.",
        textAlign: TextAlign.center,
        style: context.theme.textTheme.bodyMedium?.copyWith(
          color: context.colors.contentSecondary,
        ),
      ),
      SizedBox(height: context.spacing.space6),
      Center(
        child: Button(
          label: "Close",
          strength: ButtonStrength.solid,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
    ],
  );
}
