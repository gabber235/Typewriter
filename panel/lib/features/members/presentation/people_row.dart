import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One line of the People page. Selecting it works as on every other page.
class PeopleRow extends HookWidget {
  const PeopleRow({required this.id, required this.child, super.key});

  final PeopleIdentifier id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final focus = useFocusNode();
    final corners = context.shapes.mediumBorderRadius;
    final change = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return Padding(
      // Keeps two selected rows apart.
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Selector(
        selectableId: id,
        focusNode: focus,
        builder: (isSelected, isFocused, isHovered) => AnimatedContainer(
          duration: change,
          decoration: BoxDecoration(
            borderRadius: corners,
            color: isSelected
                ? context.colors.selectionContainer
                : context.colors.selectionContainer.withValues(alpha: 0),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: corners,
            border: Border.fromBorderSide(
              FocusHighlight.focusBorder(
                context,
                isFocused ? FocusType.focus : FocusType.none,
              ),
            ),
          ),
          child: Shine(borderRadius: corners, child: child),
        ),
      ),
    );
  }
}

/// What stands in a [PeopleRow]: who or what it is at the start, and what is
/// known about it at the end, so that the ends of all rows line up.
class PeopleRowFace extends StatelessWidget {
  const PeopleRowFace({
    required this.picture,
    required this.title,
    required this.below,
    this.details,
    this.trailing,
    super.key,
  });

  final Widget picture;
  final String title;

  /// One small line under the title.
  final Widget below;

  /// Stands at the end, or under the rest where there is no room beside it.
  final Widget? details;

  /// What counts down stands after [details], in a column of its own.
  final Widget? trailing;

  /// A narrower row has no room beside a name.
  static const _beside = 500.0;

  /// Fits the longest time left, so that what stands before it lines up from
  /// row to row.
  static const _trailingWidth = 124.0;

  /// Whether the details at [context] stand beside a text, in one line.
  static bool isBeside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DetailsSide>()?.beside ??
      false;

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final texts = context.theme.textTheme;
    final small = texts.bodySmall?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    return LayoutBuilder(
      builder: (context, place) {
        final beside = place.maxWidth >= _beside;
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: texts.titleSmall,
            ),
            DefaultTextStyle.merge(style: small, child: below),
            if (!beside)
              if (details case final details?)
                Padding(
                  padding: EdgeInsets.only(top: space.space1),
                  child: details,
                ),
          ],
        );
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: EdgeInsets.all(space.space2),
            child: Row(
              children: [
                picture,
                SizedBox(width: space.space3),
                Expanded(
                  child: switch (details) {
                    final details? when beside => TextFirst(
                      gap: space.space4,
                      text: text,
                      details: _DetailsSide(beside: true, child: details),
                    ),
                    _ => text,
                  },
                ),
                if (trailing case final trailing?)
                  if (beside)
                    SizedBox(
                      width: _trailingWidth,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: trailing,
                      ),
                    )
                  else ...[
                    SizedBox(width: space.space2),
                    trailing,
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DetailsSide extends InheritedWidget {
  const _DetailsSide({required this.beside, required super.child});

  final bool beside;

  @override
  bool updateShouldNotify(_DetailsSide old) => old.beside != beside;
}

class JoinRequestFace extends StatelessWidget {
  const JoinRequestFace(this.request, {super.key});

  final skir.OrganizationJoinRequest request;

  @override
  Widget build(BuildContext context) => PeopleRowFace(
    picture: PersonPicture(request.picture),
    title: request.shownName,
    below: TimeAgo(request.requestedAt, prefix: "Asked "),
    trailing: CountdownBadge(
      start: request.requestedAt,
      end: request.expiresAt,
    ),
  );
}

class MemberFace extends ConsumerWidget {
  const MemberFace(this.member, {super.key});

  final skir.OrganizationMember member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final you = ref.watch(
      userIdProvider.select((user) => user.value == member.userId.id),
    );
    return PeopleRowFace(
      picture: PersonPicture(member.picture),
      title: member.shownName,
      below: TimeAgo(
        member.joinedAt,
        prefix: you ? "This is you, joined " : "Joined ",
      ),
      details: RoleNames(member.roles),
    );
  }
}

class InviteLinkFace extends ConsumerWidget {
  const InviteLinkFace(
    this.link, {
    required this.roles,
    required this.members,
    super.key,
  });

  final skir.JoinCode link;
  final List<skir.OrganizationRole> roles;

  /// Whoever made it is one of them, unless they left.
  final List<skir.OrganizationMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final given = link.rolesIn(roles);
    final you = ref.watch(userIdProvider).value;
    return PeopleRowFace(
      picture: InviteTicket.of(link, given),
      title: link.purpose,
      below: _KeptEnd(
        start: "Made by ${link.makerAmong(members, you: you)},",
        end: " ${link.usage}",
      ),
      details: link.asksFirst
          ? const FactTag(
              mark: Icon(InviteIcons.asksFirst),
              label: "You decide",
            )
          : RoleNames(given),
      trailing: CountdownBadge(start: link.createdAt, end: link.expiresAt),
    );
  }
}

/// One line of which [end] stays whole when a long [start] has to be cut.
class _KeptEnd extends StatelessWidget {
  const _KeptEnd({required this.start, required this.end});

  final String start;
  final String end;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(start, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        Text(end, maxLines: 1),
      ],
    ),
  );
}
