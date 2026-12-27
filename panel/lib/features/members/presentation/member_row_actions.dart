import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Removes one member from the organization, at the end of their row.
///
/// The row presses it through [removing] with the delete command.
class MemberRowActions extends ConsumerWidget {
  const MemberRowActions({
    required this.member,
    required this.removing,
    super.key,
  });

  final skir.OrganizationMember member;
  final ButtonController removing;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
    child: Button.icon(
      label: "Remove member",
      command: ItemCommands.delete,
      icon: const Icon(Icons.person_remove_outlined),
      color: context.colors.danger,
      hold: member.removal,
      controller: removing,
      onPressed: () => ref.executeMembership(
        ref.membershipCommands.remove(member.userId),
        (response) => response.requireAccepted(),
      ),
    ),
  );
}

extension MemberRemoval on skir.OrganizationMember {
  ButtonHold get removal => ButtonHold.heavy(
    "${name ?? email ?? "This member"} loses access straight away.",
  );
}
