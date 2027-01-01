import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "people_operations.g.dart";

/// Everything a person can do with what they selected on the People page. The
/// inspector, the menu and the keys all take it from here.
const peopleOperations = <SelectionOperation>[
  LetInOperation(),
  CopyInviteLinkOperation(),
  DeclineOperation(),
  RemoveMemberOperation(),
  RevokeInviteLinkOperation(),
];

/// Whether the card that invites people is open.
@Riverpod(keepAlive: true)
Raw<AnchoredPopupController> invitePopup(Ref ref) {
  final controller = AnchoredPopupController();
  ref.onDispose(controller.dispose);
  return controller;
}

/// Presses the button of one operation in the inspector, for its keys.
@Riverpod(keepAlive: true)
Raw<ButtonController> peopleButton(Ref ref, String operation) {
  final controller = ButtonController();
  ref.onDispose(controller.dispose);
  return controller;
}

/// One thing to do with one kind of thing on the page.
///
/// It tells what went wrong at its button, or in a notice once that is gone:
/// whoever is declined leaves the page, and the inspector with them, before
/// the server answers.
abstract class PeopleOperation<S extends PeopleSelectable>
    extends ShortcutableOperation {
  const PeopleOperation();

  IconData get icon;

  /// What the button says while it runs, and for a moment afterwards.
  String? get busyLabel => null;
  String? get doneLabel => null;

  ButtonStrength get strength => ButtonStrength.soft;

  /// Whether it cannot be undone, which its color then says.
  bool get takesAway => false;

  ButtonHold? holdFor(List<S> selection) => null;

  /// The label with what it does to this selection, such as its count.
  String labelFor(List<S> selection) =>
      selection.length == 1 ? name : "$name (${selection.length})";

  Future<void> run(ProviderContainer container, List<S> selection);

  @override
  bool canExecuteOn(List<Selectable> selection) =>
      selection.isNotEmpty && selection.every((it) => it is S);

  @override
  ActionShortcut shortcutFor(List<Selectable> selection) {
    final hold = holdFor(selection.whereType<S>().toList());
    return ActionShortcut(
      command: command,
      label: name,
      description: description,
      priority: command == ItemCommands.mainAction ? 11 : 10,
      hold: hold,
      destructive: takesAway,
      onInvoke: (ref) => ref.read(peopleButtonProvider(name)).press(),
      onHeld: hold == null
          ? null
          : (ref) => ref.read(peopleButtonProvider(name)).act(),
    );
  }

  @override
  Future<void> executeOn(WidgetRef ref) async {
    final context = ref.context;
    final teller = Teller.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final selection = container
        .read(selectedProvider)
        .requireValue
        .whereType<S>()
        .toList();
    try {
      await run(container, selection);
    } on Exception catch (error) {
      if (context.mounted) rethrow;
      teller.problem(ButtonFault(error).message);
    }
  }

  @override
  MenuItem menuItem(WidgetRef ref) {
    final context = ref.context;
    return MenuItem(
      icon: Icon(icon),
      label: menuLabel(ref),
      command: command,
      color: takesAway ? context.colors.contentDanger : null,
      hold: holdFor(_selected(ref)),
      onPressed: () => unawaited(_fromMenu(ref)),
    );
  }

  List<S> _selected(WidgetRef ref) =>
      (ref.read(selectedProvider).value ?? const []).whereType<S>().toList();

  String menuLabel(WidgetRef ref) => labelFor(_selected(ref));

  /// The menu is gone by the time it ends, so it tells everything itself.
  Future<void> _fromMenu(WidgetRef ref) async {
    final teller = Teller.of(ref.context);
    try {
      await executeOn(ref);
      if (doneLabel case final done?) teller.done(done);
    } on Exception catch (error) {
      teller.problem(ButtonFault(error).message);
    }
  }

  @override
  Widget inspectorButton(List<Selectable> selection) =>
      PeopleOperationButton<S>(
        key: ValueKey(name),
        operation: this,
        selection: selection.whereType<S>().toList(),
      );
}

/// The button of a [PeopleOperation] in the inspector.
class PeopleOperationButton<S extends PeopleSelectable> extends ConsumerWidget {
  const PeopleOperationButton({
    required this.operation,
    required this.selection,
    this.available = true,
    this.tooltip,
    super.key,
  });

  final PeopleOperation<S> operation;
  final List<S> selection;
  final bool available;
  final String? tooltip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Button(
    label: operation.labelFor(selection),
    icon: Icon(operation.icon),
    strength: operation.strength,
    color: operation.takesAway ? context.colors.danger : null,
    busyLabel: operation.busyLabel,
    doneLabel: operation.doneLabel,
    hold: operation.holdFor(selection),
    command: operation.command,
    tooltip: tooltip,
    controller: ref.watch(peopleButtonProvider(operation.name)),
    onPressed: available ? () => operation.executeOn(ref) : null,
  );
}

/// Lets everyone in who asked, all with the same roles.
class LetInOperation extends PeopleOperation<JoinRequestSelectable> {
  const LetInOperation();

  @override
  String get name => "Let in";
  @override
  String get description => "Make them a member with the chosen roles";
  @override
  Command get command => ItemCommands.mainAction;
  @override
  IconData get icon => Icons.how_to_reg_rounded;
  @override
  ButtonStrength get strength => ButtonStrength.solid;
  @override
  String get busyLabel => "Letting in";

  /// Says the roles, which the menu itself does not offer.
  @override
  String menuLabel(WidgetRef ref) {
    final roles = [for (final role in ref.watch(letInRolesProvider)) role.name];
    return roles.isEmpty
        ? super.menuLabel(ref)
        : "${super.menuLabel(ref)} as ${roles.spoken}";
  }

  @override
  Future<void> run(
    ProviderContainer container,
    List<JoinRequestSelectable> selection,
  ) {
    final roles = container.read(letInRolesProvider);
    if (roles.isEmpty) throw const ToldFailure("Choose a role first");
    return container.executeMembership(
      container.membershipCommands.approve([
        for (final request in selection) request.id.record,
      ], roles),
      (response) => response.requireAccepted(),
    );
  }

  @override
  Widget inspectorButton(List<Selectable> selection) => LetInControl(
    selection: selection.whereType<JoinRequestSelectable>().toList(),
    operation: this,
  );
}

/// The roles for the people who are let in, above the button that does it.
class LetInControl extends ConsumerWidget {
  const LetInControl({
    required this.selection,
    required this.operation,
    super.key,
  });

  final List<JoinRequestSelectable> selection;
  final LetInOperation operation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(letInRolesProvider);
    final roles = ref.watch(organizationRolesProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        LabelledPart(
          label: "Let in as",
          child: RoleChips(
            roles: [
              for (final role in roles)
                if (role.assignable) role,
            ],
            held: (role) =>
                chosen.contains(role) ? RoleHeld.all : RoleHeld.none,
            // The last one stays, since nobody can be a member without a role.
            locked: (role) => chosen.length == 1 && chosen.single == role
                ? RoleChips.lastOne
                : null,
            onChanged: (role, {required holds}) => ref
                .read(letInRolesProvider.notifier)
                .change(role, holds: holds),
          ),
        ),
        PeopleOperationButton(
          operation: operation,
          selection: selection,
          available: chosen.isNotEmpty,
          tooltip: chosen.isEmpty ? "Choose a role first" : null,
        ),
      ],
    );
  }
}

/// Copies one invite link, which itself stays covered.
class CopyInviteLinkOperation extends PeopleOperation<InviteLinkSelectable> {
  const CopyInviteLinkOperation();

  @override
  String get name => "Copy link";
  @override
  String get description => "Copy the invite link to send it to someone";
  @override
  Command get command => ItemCommands.copy;
  @override
  IconData get icon => Icons.content_copy_rounded;
  @override
  ButtonStrength get strength => ButtonStrength.solid;
  @override
  String get doneLabel => "Link copied";

  @override
  bool canExecuteOn(List<Selectable> selection) =>
      selection.length == 1 && super.canExecuteOn(selection);

  @override
  Future<void> run(
    ProviderContainer container,
    List<InviteLinkSelectable> selection,
  ) => copyInviteLink(selection.single.record);
}

/// Copies the address that [link] opens. A browser may refuse that.
Future<void> copyInviteLink(skir.JoinCode link) async {
  try {
    await Clipboard.setData(ClipboardData(text: joinCodeUrl(link.code)));
  } on Object {
    throw const ToldFailure("Could not copy to the clipboard");
  }
}

/// Takes something away for good, one after the other. What could not be taken
/// away is selected again, so it can be tried again.
abstract class TakeAwayOperation<S extends PeopleSelectable>
    extends PeopleOperation<S> {
  const TakeAwayOperation();

  /// What happens then, for [selection] together.
  String outcome(List<S> selection);

  Future<void> takeAway(ProviderContainer container, S item);

  @override
  Command get command => ItemCommands.delete;
  @override
  bool get takesAway => true;
  @override
  ButtonHold holdFor(List<S> selection) => ButtonHold.heavy(outcome(selection));

  @override
  Future<void> run(ProviderContainer container, List<S> selection) async {
    final failed = <(S, Object)>[];
    for (final item in selection) {
      try {
        await takeAway(container, item);
      } on Object catch (error) {
        failed.add((item, error));
      }
    }
    if (failed.isEmpty) return;
    final selected = container.read(selectionProvider);
    final lost = [
      for (final (item, _) in failed)
        if (!selected.contains(item.id)) item.id,
    ];
    // Unless the person already went on with something else.
    if (lost.isNotEmpty &&
        selected.every(selection.map((it) => it.id).contains)) {
      container.read(selectionProvider.notifier).selectAll([
        ...selected,
        ...lost,
      ]);
    }
    final what = failed.length == 1
        ? failed.single.$1.name
        : "${failed.length} of ${selection.length}";
    throw ToldFailure(
      "Could not ${name.toLowerCase()} $what. "
      "${ButtonFault(failed.first.$2).message}",
    );
  }
}

class DeclineOperation extends TakeAwayOperation<JoinRequestSelectable> {
  const DeclineOperation();

  @override
  String get name => "Decline";
  @override
  String get description => "Turn down the request to join";
  @override
  IconData get icon => Icons.close_rounded;
  @override
  String get busyLabel => "Declining";

  @override
  String outcome(List<JoinRequestSelectable> selection) => selection.length == 1
      ? "${selection.single.name} has to ask again to join."
      : "These ${selection.length} people have to ask again to join.";

  @override
  Future<void> takeAway(
    ProviderContainer container,
    JoinRequestSelectable item,
  ) => container.executeMembership(
    container.membershipCommands.decline(item.id.record),
    (response) => response.requireAccepted(),
  );
}

class RemoveMemberOperation extends TakeAwayOperation<MemberSelectable> {
  const RemoveMemberOperation();

  @override
  String get name => "Remove";
  @override
  String get description => "Take someone out of the organization";

  /// Together with the founder nobody is removed either, or some would go and
  /// others stay.
  @override
  bool canExecuteOn(List<Selectable> selection) =>
      super.canExecuteOn(selection) &&
      !selection.cast<MemberSelectable>().any((it) => it.record.alwaysStays);

  @override
  IconData get icon => Icons.person_remove_rounded;
  @override
  String get busyLabel => "Removing";

  @override
  String outcome(List<MemberSelectable> selection) => selection.length == 1
      ? "${selection.single.name} loses access straight away."
      : "These ${selection.length} people lose access straight away.";

  @override
  Future<void> takeAway(ProviderContainer container, MemberSelectable item) =>
      container.executeMembership(
        container.membershipCommands.remove(item.id.record),
        (response) => response.requireAccepted(),
      );
}

class RevokeInviteLinkOperation
    extends TakeAwayOperation<InviteLinkSelectable> {
  const RevokeInviteLinkOperation();

  @override
  String get name => "Revoke";
  @override
  String get description => "Stop an invite link from working";
  @override
  IconData get icon => Icons.link_off_rounded;
  @override
  String get busyLabel => "Revoking";

  @override
  String outcome(List<InviteLinkSelectable> selection) => selection.length == 1
      ? "Nobody can use this link anymore."
      : "Nobody can use these ${selection.length} links anymore.";

  @override
  Future<void> takeAway(
    ProviderContainer container,
    InviteLinkSelectable item,
  ) => container.executeMembership(
    container.membershipCommands.revoke(item.id.record),
    (response) => response.requireAccepted(),
  );
}
