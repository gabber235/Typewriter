import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Names a part of the inspector or of a card, right above it.
class LabelledPart extends StatelessWidget {
  const LabelledPart({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Text(
        label,
        style: context.theme.textTheme.labelMedium?.copyWith(
          color: Surface.secondaryForegroundOf(context),
        ),
      ),
      child,
    ],
  );
}

/// Things known about something, with the answers in one line.
class Facts extends StatelessWidget {
  const Facts(this.facts, {super.key});

  final Map<String, Widget> facts;

  @override
  Widget build(BuildContext context) {
    final words = context.theme.textTheme.bodyMedium;
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final MapEntry(key: name, value: answer) in facts.entries)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(
                  end: context.spacing.space4,
                ),
                child: Text(
                  name,
                  style: words?.copyWith(
                    color: Surface.secondaryForegroundOf(context),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: DefaultTextStyle.merge(style: words, child: answer),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// How long ago something was, which goes on by itself.
class TimeAgo extends HookWidget {
  const TimeAgo(this.time, {this.prefix = "", this.style, super.key});

  final DateTime time;

  /// Stands in front, such as "Asked ".
  final String prefix;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final ago = time.describeRelativeTo(now: clock.now());
    useRefreshAt(ago.nextRefreshAt);
    final words = prefix.isEmpty
        ? ago.natural
        : "$prefix${ago.natural.substring(0, 1).toLowerCase()}"
              "${ago.natural.substring(1)}";
    return Text(
      words,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// What the inspector is about: its picture, its name, and one line below.
class InspectionTitle extends StatelessWidget {
  const InspectionTitle({
    required this.picture,
    required this.title,
    this.below,
    super.key,
  });

  final Widget picture;
  final String title;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space3,
    children: [
      picture,
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.theme.textTheme.titleMedium),
            ),
            ?below,
          ],
        ),
      ),
    ],
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space4,
    children: children,
  );
}

class _PersonTitle extends StatelessWidget {
  const _PersonTitle({required this.person, required this.email});

  final PersonLook person;
  final String? email;

  @override
  Widget build(BuildContext context) => InspectionTitle(
    picture: PersonPicture(person, size: 48),
    title: person.name,
    below: switch (email?.nullIfEmpty) {
      final email? => HiddenText(
        email,
        what: "email address",
        style: context.theme.textTheme.bodySmall?.copyWith(
          color: Surface.secondaryForegroundOf(context),
        ),
      ),
      null => null,
    },
  );
}

class JoinRequestInspection extends StatelessWidget {
  const JoinRequestInspection({required this.request, super.key});

  final skir.OrganizationJoinRequest request;

  @override
  Widget build(BuildContext context) => _Body(
    children: [
      _PersonTitle(person: request.picture, email: request.userEmail),
      Facts({
        "Asked": TimeAgo(request.requestedAt),
        "Time left": CountdownBadge(
          start: request.requestedAt,
          end: request.expiresAt,
        ),
      }),
    ],
  );
}

/// Several people at once, when there is no more to say about them together.
class SeveralPeople extends StatelessWidget {
  const SeveralPeople({required this.title, required this.people, super.key});

  final String title;
  final List<PersonLook> people;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space3,
    children: [
      PeoplePictures(people),
      Semantics(
        header: true,
        child: Text(title, style: context.theme.textTheme.titleMedium),
      ),
    ],
  );
}

class MemberInspection extends StatelessWidget {
  const MemberInspection({required this.member, super.key});

  final skir.OrganizationMember member;

  @override
  Widget build(BuildContext context) => _Body(
    children: [
      _PersonTitle(person: member.picture, email: member.email),
      Facts({"Member since": Text(_day(member.joinedAt.toLocal()))}),
      MemberRolesEditor(members: [member]),
    ],
  );
}

String _day(DateTime day) =>
    "${day.day} ${calendarMonthNames[day.month - 1]} ${day.year}";

class SeveralMembersInspection extends StatelessWidget {
  const SeveralMembersInspection({required this.members, super.key});

  final List<skir.OrganizationMember> members;

  @override
  Widget build(BuildContext context) => _Body(
    children: [
      SeveralPeople(
        title: "${members.length} members",
        people: [for (final member in members) member.picture],
      ),
      MemberRolesEditor(members: members),
    ],
  );
}

/// The roles of one or more members. A change is saved at once.
class MemberRolesEditor extends ConsumerWidget {
  const MemberRolesEditor({required this.members, super.key});

  final List<skir.OrganizationMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = [
      for (final role
          in ref.watch(organizationRolesProvider).value ??
              const <skir.OrganizationRole>[])
        if (role.assignable) role,
    ];
    final fixed = members.protectedRoles;
    final note = context.theme.textTheme.bodySmall?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    return LabelledPart(
      label: "Roles",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: [
          RoleChips(
            roles: roles,
            held: members.holding,
            locked: (role) =>
                members.holding(role) == RoleHeld.all && !members.canLose(role)
                ? RoleChips.lastOne
                : null,
            onChanged: (role, {required holds}) =>
                unawaited(_change(context, ref, role, holds: holds)),
          ),
          if (roles.any((role) => members.holding(role) == RoleHeld.some))
            Text("A dash means only some of them have it.", style: note),
          if (fixed.isNotEmpty)
            Row(
              spacing: context.spacing.space2,
              children: [
                for (final role in fixed)
                  RoleName(role, icon: Icons.lock_outline_rounded),
                Expanded(
                  child: Text(
                    members.length == 1
                        ? "The founder cannot be removed."
                        : "The founder cannot be removed. Leave them out to "
                              "remove the others.",
                    style: note,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    skir.OrganizationRole role, {
    required bool holds,
  }) async {
    final teller = Notices.of(context);
    try {
      await ref
          .read(memberRoleChangesProvider.notifier)
          .change(members, role, holds: holds);
    } on Object catch (error) {
      teller.problem("The roles did not change. ${ButtonFault(error).message}");
    }
  }
}

class InviteLinkInspection extends ConsumerWidget {
  const InviteLinkInspection({required this.link, super.key});

  final skir.JoinCode link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = link.rolesIn(
      ref.watch(organizationRolesProvider).value ?? const [],
    );
    final members = ref.watch(visibleOrganizationMembersProvider).value;
    return _Body(
      children: [
        InspectionTitle(
          picture: InviteTicket.of(link, roles, size: 48),
          title: link.purpose,
          below: Text(
            link.consequence,
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: Surface.secondaryForegroundOf(context),
            ),
          ),
        ),
        Facts({
          if (roles.isNotEmpty) "As": RoleNames(roles),
          "Works": Text(link.singleUse ? "Once" : "Every time"),
          "Used": Text(switch (link.uses) {
            0 => "Not yet",
            1 => "Once",
            final uses => "$uses times",
          }),
          if (members != null) "Made by": _Maker(link: link, members: members),
          "Made": TimeAgo(link.createdAt),
          "Time left": CountdownBadge(
            start: link.createdAt,
            end: link.expiresAt,
          ),
          if (link.expiresAt case final end?)
            "Until": Text(end.toLocal().spokenMoment),
          "Code": HiddenText(link.code.id, what: "join code"),
        }),
      ],
    );
  }
}

class _Maker extends ConsumerWidget {
  const _Maker({required this.link, required this.members});

  final skir.JoinCode link;
  final List<skir.OrganizationMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final you = ref.watch(userIdProvider).value;
    final name = link.makerAmong(members, you: you);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space2,
      children: [
        if (link.makerIn(members) case final maker?)
          PersonPicture(maker.picture, size: 20),
        Flexible(
          child: Text(
            "${name.characters.first.toUpperCase()}${name.characters.skip(1)}",
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class SeveralInviteLinksInspection extends ConsumerWidget {
  const SeveralInviteLinksInspection({required this.links, super.key});

  final List<skir.JoinCode> links;

  static const _most = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = ref.watch(organizationRolesProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space2,
          children: [
            for (final link in links.take(_most))
              InviteTicket.of(link, link.rolesIn(roles), size: 40),
          ],
        ),
        Semantics(
          header: true,
          child: Text(
            "${links.length} invite links",
            style: context.theme.textTheme.titleMedium,
          ),
        ),
      ],
    );
  }
}

extension SpokenMoment on DateTime {
  /// Such as "4 January 2027, 14:05".
  String get spokenMoment {
    String two(int amount) => amount.toString().padLeft(2, "0");
    return "${_day(this)}, ${two(hour)}:${two(minute)}";
  }
}
