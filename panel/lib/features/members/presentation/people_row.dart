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

/// What stands in a [PeopleRow]. The same parts begin at the same place in
/// every row, whatever the row is about.
class PeopleRowFace extends StatelessWidget {
  const PeopleRowFace({
    required this.picture,
    required this.title,
    this.detail,
    this.trailing,
    super.key,
  });

  final Widget picture;
  final String title;

  /// Stands beside the title, or below it where there is little room.
  final Widget? detail;
  final Widget? trailing;

  /// A narrower row takes two lines.
  static const _oneLine = 560.0;

  /// Kept free in every row of one line, so what stands before it lines up
  /// from row to row. Fits the longest time left.
  static const _trailingWidth = 104.0;

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final name = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.theme.textTheme.titleSmall,
    );
    final detail = this.detail == null
        ? null
        : DefaultTextStyle.merge(
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: Surface.secondaryForegroundOf(context),
            ),
            child: this.detail!,
          );
    return LayoutBuilder(
      builder: (context, place) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: space.space2,
            vertical: space.space2,
          ),
          child: Row(
            children: [
              picture,
              SizedBox(width: space.space3),
              if (place.maxWidth >= _oneLine) ...[
                Expanded(flex: 5, child: name),
                SizedBox(width: space.space4),
                Expanded(
                  flex: 6,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: detail,
                  ),
                ),
                SizedBox(width: space.space3),
                SizedBox(
                  width: _trailingWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailing,
                  ),
                ),
              ] else ...[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 3,
                    children: [name, ?detail],
                  ),
                ),
                if (trailing case final trailing?) ...[
                  SizedBox(width: space.space3),
                  trailing,
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class JoinRequestFace extends StatelessWidget {
  const JoinRequestFace(this.request, {super.key});

  final skir.OrganizationJoinRequest request;

  @override
  Widget build(BuildContext context) => PeopleRowFace(
    picture: PersonPicture(request.picture),
    title: request.shownName,
    detail: TimeAgo(request.requestedAt, prefix: "Asked "),
    trailing: CountdownBadge(
      start: request.requestedAt,
      end: request.expiresAt,
    ),
  );
}

class MemberFace extends StatelessWidget {
  const MemberFace(this.member, {super.key});

  final skir.OrganizationMember member;

  @override
  Widget build(BuildContext context) => PeopleRowFace(
    picture: PersonPicture(member.picture),
    title: member.shownName,
    detail: RoleNames(member.roles),
  );
}

class InviteLinkFace extends StatelessWidget {
  const InviteLinkFace(this.link, {required this.roles, super.key});

  final skir.JoinCode link;
  final List<skir.OrganizationRole> roles;

  @override
  Widget build(BuildContext context) => PeopleRowFace(
    picture: const InviteLinkMark(),
    title: link.purpose(roles),
    detail: Text(link.reuse, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: CountdownBadge(start: link.createdAt, end: link.expiresAt),
  );
}
