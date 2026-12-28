import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The main thing to do on the People page: a button that opens a card, whose
/// own button makes a link and copies it.
class InvitePeople extends StatelessWidget {
  const InvitePeople({required this.popup, super.key});

  static const label = "Invite people";

  final AnchoredPopupController popup;

  @override
  Widget build(BuildContext context) {
    Widget trigger(BuildContext context, VoidCallback show) => Button(
      label: label,
      icon: const Icon(Icons.person_add_alt_1_rounded),
      strength: ButtonStrength.solid,
      size: ButtonSize.large,
      command: ItemCommands.create,
      onPressed: show,
    );
    Widget card(BuildContext context, VoidCallback close) =>
        InviteCard(close: close);
    return SheetOnPhone(
      controller: popup,
      content: card,
      trigger: trigger(context, popup.openFocused),
      popup: AnchoredPopup(
        controller: popup,
        previews: false,
        targetAnchor: Alignment.topRight,
        popupAnchor: Alignment.bottomRight,
        offset: Offset(0, -context.spacing.space2),
        maxWidth: 380,
        maxHeight: 560,
        builder: trigger,
        popupBuilder: card,
      ),
    );
  }
}

/// How long a new link works.
enum _Lasts {
  day("1 day", Duration(days: 1)),
  week("7 days", Duration(days: 7)),
  month("30 days", Duration(days: 30)),
  always("Always", null);

  const _Lasts(this.label, this.time);

  final String label;
  final Duration? time;
}

/// What a new invite link does. It begins with the safest answers, so one
/// press is enough.
class InviteCard extends HookConsumerWidget {
  const InviteCard({required this.close, super.key});

  final VoidCallback close;

  /// Long enough to read that the link is copied.
  static const _readsDone = Duration(milliseconds: 1100);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = [
      for (final role
          in ref.watch(organizationRolesProvider).value ??
              const <skir.OrganizationRole>[])
        if (role.assignable) role,
    ];
    final asksFirst = useState(true);
    final once = useState(true);
    final lasts = useState(_Lasts.week);
    final chosen = useState<Set<skir.RecordId>?>(null);
    final picked = [
      for (final role in roles)
        if (chosen.value?.contains(role.roleId) ?? role.defaultRole) role,
    ];
    // Copying may fail after the link was made. The next press then copies
    // that one, unless the person wants another link by now.
    final made = useRef<skir.JoinCode?>(null);
    useEffect(() {
      made.value = null;
      return null;
    }, [asksFirst.value, once.value, lasts.value, chosen.value]);
    final closing = useRef<Timer?>(null);
    useEffect(
      () =>
          () => closing.value?.cancel(),
      const [],
    );

    Future<void> invite() async {
      final teller = Notices.of(context);
      final container = ProviderScope.containerOf(context, listen: false);
      final options = JoinCodeOptions(
        singleUse: once.value,
        expiration: switch (lasts.value.time) {
          final time? => JoinCodeExpiration.duration(time),
          null => const JoinCodeExpiration.never(),
        },
        autoAcceptRoleIds: [
          if (!asksFirst.value)
            for (final role in picked) role.roleId,
        ],
      );
      Future<skir.JoinCode> make() => container.executeMembership(
        container.membershipCommands.generate(options: options),
        (response) => response.requireAccepted(),
      );
      final link = made.value ??= await make();
      try {
        await copyInviteLink(link);
      } on ToldFailure {
        const problem =
            "The link is made but not copied. You find it under Invite links.";
        if (context.mounted) throw const ToldFailure(problem);
        return teller.problem(problem);
      }
      // Someone who closed the card still wants to know.
      if (!context.mounted) return teller.done("Invite link copied");
      closing.value = Timer(_readsDone, close);
    }

    final needsRole = !asksFirst.value && picked.isEmpty;
    return DialogMainAction(
      child: ManagedActionSet(
        shortcuts: [
          // Nearer than the dialog, which keeps this key for the selection.
          ActionShortcut(
            command: NavigationCommands.dismiss,
            priority: 100,
            show: false,
            onInvoke: (_) => close(),
          ),
        ],
        child: SingleChildScrollView(
          padding: EdgeInsets.all(context.spacing.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space4,
            children: [
              Semantics(
                header: true,
                child: Text(
                  InvitePeople.label,
                  style: context.theme.textTheme.titleMedium,
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LabelledPart(
                    label: "Whoever opens the link",
                    child: ChoiceBar(
                      semanticLabel: "Whoever opens the link",
                      choices: const [
                        Choice(value: true, label: "Asks first"),
                        Choice(value: false, label: "Is let in"),
                      ],
                      selected: asksFirst.value,
                      onSelected: (value) => asksFirst.value = value,
                    ),
                  ),
                  ElasticMessageSwitcher(
                    child: asksFirst.value
                        ? null
                        : Padding(
                            key: const ValueKey("roles"),
                            padding: EdgeInsets.only(
                              top: context.spacing.space3,
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: LabelledPart(
                                label: "As",
                                child: RoleChips(
                                  roles: roles,
                                  held: (role) => picked.contains(role)
                                      ? RoleHeld.all
                                      : RoleHeld.none,
                                  locked: (role) =>
                                      picked.length == 1 &&
                                          picked.single == role
                                      ? RoleChips.lastOne
                                      : null,
                                  onChanged: (role, {required holds}) =>
                                      chosen.value = {
                                        for (final other in picked)
                                          if (other != role) other.roleId,
                                        if (holds) role.roleId,
                                      },
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
              LabelledPart(
                label: "The link works",
                child: ChoiceBar(
                  semanticLabel: "How often the link works",
                  choices: const [
                    Choice(value: true, label: "Once"),
                    Choice(value: false, label: "More often"),
                  ],
                  selected: once.value,
                  onSelected: (value) => once.value = value,
                ),
              ),
              LabelledPart(
                label: "For",
                child: ChoiceBar(
                  semanticLabel: "How long the link works",
                  choices: [
                    for (final time in _Lasts.values)
                      Choice(value: time, label: time.label),
                  ],
                  selected: lasts.value,
                  onSelected: (value) => lasts.value = value,
                ),
              ),
              Button(
                label: "Copy invite link",
                busyLabel: "Making the link",
                doneLabel: "Link copied",
                icon: const Icon(Icons.link_rounded),
                strength: ButtonStrength.solid,
                autofocus: true,
                tooltip: needsRole ? "Choose a role first" : null,
                onPressed: needsRole ? null : invite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
