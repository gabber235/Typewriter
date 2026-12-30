part of "route.dart";

/// Asks to join an organization with an invite somebody sent, on the page
/// itself.
class _JoinField extends HookConsumerWidget {
  const _JoinField({
    required this.waiting,
    this.autofocus = false,
    this.onUsed,
  });

  /// How many answers a person waits for already.
  final int waiting;
  final bool autofocus;
  final VoidCallback? onUsed;

  static const _codeWorks = "Only the code works too.";
  static const _nothing = "There is no invite in this.";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = useTextEditingController();
    final asking = useButtonController();
    useListenable(invite);
    final code = joinCodeIn(invite.text);
    final full = waiting >= UserJoinRequests.mostPending;
    final help = full
        ? JoinRefusal.waitsForTooMany.message
        : code == null && invite.text.trim().length > 3
        ? _nothing
        : _codeWorks;

    Future<void> ask() async {
      final requests = ref.read(userJoinRequestsProvider.notifier);
      await tellingFailures(
        context,
        (told) => requests.requestToJoin(code!, told: told),
        unsure: _unsureWhetherAsked,
      );
      if (!context.mounted) return;
      invite.clear();
      onUsed?.call();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: context.spacing.space2,
          children: [
            Expanded(
              child: EditorTextField(
                controller: invite,
                autofocus: autofocus,
                enabled: !full,
                // Whoever has the link can use it.
                entry: const TextEntry(hidden: true, suggestions: false),
                semanticLabel: "Invite link or code",
                semanticHint: help,
                look: const FieldLook(
                  hint: "Paste an invite link",
                  leading: Icon(Icons.link_rounded),
                ),
                onSubmitted: (_) => asking.press(),
              ),
            ),
            Button(
              label: "Join",
              busyLabel: "Asking",
              controller: asking,
              onPressed: full || code == null ? null : ask,
            ),
          ],
        ),
        _SteadyHelp(help, others: const [_codeWorks, _nothing]),
      ],
    );
  }
}

const _unsureWhetherAsked =
    "No answer came. Use the link again to be sure that they have your "
    "request.";

/// The same in a popup or sheet.
class _JoinCard extends StatelessWidget {
  const _JoinCard({required this.waiting, required this.onUsed});

  final int waiting;
  final VoidCallback onUsed;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text("Join with a link", style: Theme.of(context).textTheme.titleMedium),
      SizedBox(height: context.spacing.space3),
      _JoinField(waiting: waiting, autofocus: true, onUsed: onUsed),
    ],
  );
}
