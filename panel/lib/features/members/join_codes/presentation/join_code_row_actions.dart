import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What revoking one join code does.
const joinCodeRevocation = ButtonHold.heavy("Nobody can join with it anymore.");

/// Revokes one join code, at the end of its row.
///
/// The row presses it through [revoking] with the delete command.
class JoinCodeRowActions extends ConsumerWidget {
  const JoinCodeRowActions({
    required this.code,
    required this.revoking,
    super.key,
  });

  final skir.JoinCode code;
  final ButtonController revoking;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
    child: Button.icon(
      label: "Revoke join code",
      command: ItemCommands.delete,
      icon: const Icon(Icons.link_off),
      color: context.colors.danger,
      hold: joinCodeRevocation,
      controller: revoking,
      onPressed: () => ref.executeMembership(
        ref.membershipCommands.revoke(code.code),
        (response) => response.requireAccepted(),
      ),
    ),
  );
}
