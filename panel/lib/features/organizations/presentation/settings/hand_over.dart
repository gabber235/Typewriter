part of "settings.dart";

/// Lets the founder make somebody else the founder.
class HandOverRow extends ConsumerWidget {
  const HandOverRow(this.organization, {super.key});

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alone = ref.watch(organizationSizeProvider).people == 1;
    return _LastingThing(
      icon: Icons.swap_horiz_rounded,
      title: "Hand over the organization",
      text: alone
          ? "You are the only one here. Invite the person who takes over "
                "first."
          : "Someone else becomes the founder, and you stay as a member.",
      button: alone
          ? Button(label: "Invite", onPressed: () => _toPeople(context))
          : Button(
              label: "Hand over",
              onPressed: () => unawaited(
                showAdvancedDialog<void>(
                  context: context,
                  builder: (_) =>
                      _LastingDialog(child: HandOverCard(organization)),
                ),
              ),
            ),
    );
  }
}

/// The frame of a dialog about something lasting.
class _LastingDialog extends StatelessWidget {
  const _LastingDialog({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: SingleChildScrollView(
        padding: EdgeInsets.all(
          context.isMobile ? context.spacing.space4 : context.spacing.space6,
        ),
        child: child,
      ),
    ),
  );
}

/// Chooses the next founder and says what changes for both.
class HandOverCard extends HookConsumerWidget {
  const HandOverCard(this.organization, {super.key});

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = useState<skir.OrganizationMember?>(null);
    final members =
        ref.watch(organizationMembersProvider).value ??
        const <skir.OrganizationMember>[];
    final others = [
      for (final member in members)
        if (member.userId != organization.founderId) member,
    ];
    final next = chosen.value;
    final gone = next != null && !others.any((it) => it.userId == next.userId);
    final you = members.firstWhereOrNull(
      (it) => it.userId == organization.founderId,
    );
    final defaults = [
      for (final role
          in ref.watch(organizationRolesProvider).value ??
              const <skir.OrganizationRole>[])
        if (role.defaultRole) role,
    ];
    final name = organization.name.formatted;
    final spacing = context.spacing;

    Future<void> handOver() => tellingFailures(context, (_) async {
      final navigator = Navigator.of(context);
      await ProviderScope.containerOf(
        context,
        listen: false,
      ).handOver(organization.organizationId, next!);
      if (navigator.mounted && context.mounted) navigator.pop();
    }, unsure: "It is not sure that $name was handed over. Try again.");

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("Hand over $name", style: context.theme.textTheme.titleLarge),
        SizedBox(height: spacing.space4),
        Dropdown<skir.RecordId>(
          semanticLabel: "New founder",
          initialization: SelectionInitializationPolicy.explicit,
          look: FieldLook(
            hint: "Choose the new founder",
            error: gone
                ? "${next.shownName} is no longer a member. Choose someone "
                      "else."
                : null,
          ),
          choices: [
            for (final member in others)
              Choice(
                value: member.userId,
                label: member.shownName,
                icon: PersonPicture(member.picture, size: 22),
              ),
          ],
          selected: gone ? null : next?.userId,
          onSelected: (id) =>
              chosen.value = others.firstWhereOrNull((it) => it.userId == id),
        ),
        SizedBox(height: spacing.space4),
        _After(
          person: gone ? null : next?.picture,
          title: next == null || gone ? "The new founder" : next.shownName,
          text:
              "Can rename $name, hand it over and delete it. They are told "
              "about it.",
        ),
        SizedBox(height: spacing.space3),
        _After(
          person: you?.picture,
          title: "You",
          text: "Stay a member, without these settings.",
          roles: you?.rolesWithoutFounding(defaults) ?? const [],
        ),
        SizedBox(height: spacing.space6),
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
              label: "Hand over",
              busyLabel: "Handing over",
              color: context.colors.contentDanger,
              strength: ButtonStrength.solid,
              tooltip: next == null || gone ? "Choose someone first" : null,
              hold: next == null
                  ? null
                  : ButtonHold.heavy(
                      "${next.shownName} becomes the founder straight away. "
                      "Only they can hand it back.",
                    ),
              onPressed: next == null || gone ? null : handOver,
            ),
          ],
        ),
      ],
    );
  }
}

extension on skir.OrganizationMember {
  /// What a founder keeps after handing over. Nobody is left without a role.
  List<skir.OrganizationRole> rolesWithoutFounding(
    List<skir.OrganizationRole> defaults,
  ) {
    final kept = [
      for (final role in roles)
        if (role.assignable) role,
    ];
    return kept.isEmpty ? defaults : kept;
  }
}

/// How it is for one of the two afterwards.
class _After extends StatelessWidget {
  const _After({
    required this.person,
    required this.title,
    required this.text,
    this.roles = const [],
  });

  /// Null while nobody is chosen.
  final PersonLook? person;
  final String title;
  final String text;
  final List<skir.OrganizationRole> roles;

  static const _picture = 40.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        SizedBox.square(
          dimension: _picture,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: switch (person) {
              final person? => PersonPicture(
                person,
                key: ValueKey(person),
                size: _picture,
              ),
              null => CircleAvatar(
                radius: _picture / 2,
                backgroundColor: WellColors.of(context).fill,
                child: Icon(
                  Icons.person_outline_rounded,
                  size: 20,
                  color: context.colors.contentSecondary,
                ),
              ),
            },
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.spacing.space1,
            children: [
              Text(title, style: texts.titleSmall),
              Text(
                text,
                style: texts.bodyMedium?.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
              if (roles.isNotEmpty)
                Wrap(
                  spacing: context.spacing.space1,
                  runSpacing: context.spacing.space1,
                  children: [for (final role in roles) RoleName(role)],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
