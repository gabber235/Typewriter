import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Everyone in the organization, whoever wants in, and the links that let
/// someone in.
@RoutePage()
class PeoplePage extends HookConsumerWidget {
  const PeoplePage({super.key});

  /// The end of a list is only known once it is built.
  static const _mostScrolls = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(peopleProvider);
    final invite = ref.watch(invitePopupProvider);
    final scroll = useScrollController();
    final space = context.spacing;

    // A person sees what they made: its row has the keyboard and is selected.
    Future<void> showMade(skir.JoinCode link) async {
      final id = InviteLinkIdentifier(link.code);
      // A long list only builds the row once it comes near.
      for (var tries = 0; tries < _mostScrolls; tries++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;
        if (SelectableScope.placeOf(id) != null || !scroll.hasClients) break;
        final end = scroll.position.maxScrollExtent;
        if (MediaQuery.disableAnimationsOf(context)) {
          scroll.jumpTo(end);
        } else {
          await scroll.animateTo(
            end,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOutCubic,
          );
        }
      }
      if (!context.mounted) return;
      ref.read(selectionProvider.notifier).selectAll([id]);
      SelectableScope.focus(id);
    }

    return PagePane(
      id: "people",
      child: Section(
        margin: EdgeInsets.zero,
        child: ManagedActionSet(
          shortcuts: [
            // The page route would answer Escape before the shell can.
            ...ref.watch(selectionClearingShortcutsProvider),
            ActionShortcut(
              command: ItemCommands.create,
              label: InvitePeople.label,
              description: InvitePeople.label,
              priority: 100,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              onInvoke: (_) => invite.openFocused(),
            ),
          ],
          child: SelectionOrder(
            groups: people.value?.lists ?? const [],
            child: ClearsSelection(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Rises(
                          child: PageHeading(
                            title: "People",
                            subtext: _status(people.value),
                          ),
                        ),
                        Expanded(
                          child: DragToSelect(
                            scroll: scroll,
                            child: CustomScrollView(
                              controller: scroll,
                              slivers: [
                                SliverPadding(
                                  // The text of a row stands below the heading.
                                  padding: EdgeInsets.symmetric(
                                    horizontal: context.responsive(
                                      mobile: space.space2,
                                      tablet: space.space4,
                                      desktop: space.space6,
                                    ),
                                  ),
                                  sliver: people.sliver(
                                    name: "People",
                                    sample: const PeopleSample(),
                                    builder: (people) =>
                                        PeopleList(people: people),
                                  ),
                                ),
                                const SliverGap(PageAction.roomBelow),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PageAction(
                    child: InvitePeople(popup: invite, onInvited: showMade),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What needs an answer, or what can be done here when nothing does. Empty
  /// while the page loads, since nobody knows yet.
  static String _status(People? people) => switch (people) {
    null => "",
    People(requests: [_]) => "1 person is waiting to join.",
    People(requests: [_, ...]) =>
      "${people.requests.length} people are waiting to join.",
    People(members: [_]) =>
      "You are the only member. Invite someone to work with you.",
    _ => "Select someone to change their roles.",
  };
}
