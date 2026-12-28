import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The main thing to do on the People page: a button that opens a card, whose
/// own button makes a link and copies it.
class InvitePeople extends StatelessWidget {
  const InvitePeople({required this.popup, required this.onInvited, super.key});

  static const label = "Invite people";

  final AnchoredPopupController popup;

  /// Told about the new link once the card that made it is gone.
  final ValueChanged<skir.JoinCode> onInvited;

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
    Widget card(BuildContext context, VoidCallback close) => InviteCard(
      onInvited: (link) {
        close();
        onInvited(link);
      },
      close: close,
    );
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
        maxWidth: 416,
        maxHeight: 640,
        builder: trigger,
        popupBuilder: card,
      ),
    );
  }
}

/// How long a link works, which people also count in months.
class _LinkTime extends DurationFormat {
  const _LinkTime()
    : super(
        minimum: const Duration(minutes: 5),
        maximum: const Duration(days: 365),
      );

  static final _months = RegExp(
    r"(\d+)\s*(mo|months?)\b",
    caseSensitive: false,
  );

  @override
  String get hint => "Such as 5m, 12h or 2 months";

  @override
  Duration read(String text) => super.read(
    text.replaceAllMapped(_months, (it) => "${int.parse(it[1]!) * 30}d"),
  );

  /// Why [text] is no time for a link, or null. No text is no end.
  String? problemIn(String text) {
    if (text.trim().isEmpty) return null;
    try {
      return check(read(text));
    } on FormatException catch (error) {
      return error.message;
    }
  }
}

/// What a new invite link does. It begins with the safest answers, so one
/// press is enough.
class InviteCard extends HookConsumerWidget {
  const InviteCard({required this.onInvited, required this.close, super.key});

  /// Told about the link once it is copied and a person could read so.
  final ValueChanged<skir.JoinCode> onInvited;
  final VoidCallback close;

  static const _time = _LinkTime();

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
    final lasts = useState<Duration?>(const Duration(days: 7));
    final written = useTextEditingController();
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
      if (_time.problemIn(written.text) case final problem?) {
        throw ToldFailure(problem);
      }
      final teller = Notices.of(context);
      final container = ProviderScope.containerOf(context, listen: false);
      final options = JoinCodeOptions(
        singleUse: once.value,
        expiration: switch (lasts.value) {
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
      final skir.JoinCode link;
      try {
        link = made.value ??= await make();
      } on SubmissionException catch (failure) {
        if (failure.submission.result is! SubmissionUncertain) rethrow;
        throw const ToldFailure(
          "No answer came, so the link may exist. Look under Invite links "
          "before you make another.",
        );
      }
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
      closing.value = Timer(_readsDone, () => onInvited(link));
    }

    final needsRole = !asksFirst.value && picked.isEmpty;
    return DialogMainAction(
      child: _Closes(
        close: close,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(context.spacing.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space4,
            children: [
              // The link as it will stand on the page.
              InspectionTitle(
                picture: InviteTicket(
                  asksFirst: asksFirst.value,
                  once: once.value,
                  roles: picked,
                  size: 40,
                ),
                title: InvitePeople.label,
                below: Text(
                  switch ((asksFirst.value, once.value)) {
                    (true, true) => "One person can ask to join.",
                    (true, false) => "Anyone with the link can ask to join.",
                    (false, true) => "One person is a member at once.",
                    (false, false) =>
                      "Anyone with the link is a member at once.",
                  },
                  style: context.theme.textTheme.bodySmall?.copyWith(
                    color: Surface.secondaryForegroundOf(context),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LabelledPart(
                    label: "Whoever opens the link",
                    child: _Wide(
                      child: ChoiceBar(
                        semanticLabel: "Whoever opens the link",
                        choices: const [
                          Choice(
                            value: true,
                            label: "Asks first",
                            icon: Icon(InviteIcons.asksFirst),
                          ),
                          Choice(
                            value: false,
                            label: "Is let in",
                            icon: Icon(InviteIcons.letsIn),
                          ),
                        ],
                        selected: asksFirst.value,
                        onSelected: (value) => asksFirst.value = value,
                      ),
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
                child: _Wide(
                  child: ChoiceBar(
                    semanticLabel: "How often the link works",
                    choices: const [
                      Choice(
                        value: true,
                        label: "Once",
                        icon: Icon(InviteIcons.once),
                      ),
                      Choice(
                        value: false,
                        label: "Every time",
                        icon: Icon(InviteIcons.everyTime),
                      ),
                    ],
                    selected: once.value,
                    onSelected: (value) => once.value = value,
                  ),
                ),
              ),
              LabelledPart(
                label: "For",
                child: _LinkTimeChoice(
                  time: lasts.value,
                  format: _time,
                  written: written,
                  onChanged: (time) => lasts.value = time,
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

/// Closes the card with Escape, but only once the keyboard is out of what is
/// deeper in it, such as the roles.
class _Closes extends StatelessWidget {
  const _Closes({required this.close, required this.child});

  final VoidCallback close;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DismissIntent: CallbackAction<DismissIntent>(
        onInvoke: (_) {
          close();
          return null;
        },
      ),
    },
    child: ManagedActionSet(
      shortcuts: const [
        // Nearer than the dialog, which keeps this key for the selection.
        ActionShortcut(
          command: NavigationCommands.dismiss,
          priority: 100,
          show: false,
        ),
      ],
      child: child,
    ),
  );
}

/// Quick answers for how long a link works, over a field for any other.
class _LinkTimeChoice extends StatelessWidget {
  const _LinkTimeChoice({
    required this.time,
    required this.format,
    required this.written,
    required this.onChanged,
  });

  /// Null for a link without an end.
  final Duration? time;
  final _LinkTime format;
  final TextEditingController written;
  final ValueChanged<Duration?> onChanged;

  /// Stands for no end, since a choice always has a value.
  static const _always = Duration.zero;

  static const _quick = [
    Choice(
      value: Duration(days: 1),
      label: "1 day",
      icon: Icon(Icons.today_rounded),
    ),
    Choice(
      value: Duration(days: 7),
      label: "7 days",
      icon: Icon(Icons.date_range_rounded),
    ),
    Choice(
      value: Duration(days: 30),
      label: "30 days",
      icon: Icon(Icons.calendar_month_rounded),
    ),
    Choice(
      value: _always,
      label: "Always",
      icon: Icon(Icons.all_inclusive_rounded),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final time = this.time;
    return Column(
      spacing: context.spacing.space2,
      children: [
        _Wide(
          child: ChoiceBar(
            semanticLabel: "How long the link works",
            padding: const EdgeInsets.symmetric(horizontal: 6),
            choices: _quick,
            selected: time ?? _always,
            onSelected: (picked) =>
                onChanged(picked == _always ? null : picked),
          ),
        ),
        ValidatedTextField<Duration>(
          value: time,
          format: format,
          display: format.explain,
          controller: written,
          onChanged: onChanged,
          onCleared: () => onChanged(null),
          semanticLabel: "Any other time",
          look: FieldLook(
            leading: const Icon(Icons.timer_outlined),
            help: time == null
                ? "Until you revoke it"
                : "Until ${clock.now().add(time).spokenMoment}",
          ),
        ),
      ],
    );
  }
}

/// Lets a bar take the whole width of the card, so all of them line up.
class _Wide extends StatelessWidget {
  const _Wide({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: double.infinity, child: child);
}
