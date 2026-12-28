part of "route.dart";

/// Asks to join an organization with an invite somebody sent.
class _JoinCard extends HookConsumerWidget {
  const _JoinCard({required this.waiting, required this.onAsked});

  /// How many answers a person waits for already.
  final int waiting;
  final VoidCallback onAsked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invite = useTextEditingController();
    final asking = useButtonController();
    useListenable(invite);
    final code = joinCodeIn(invite.text);
    final full = waiting >= UserJoinRequests.mostPending;

    Future<void> ask() async {
      await ref.read(userJoinRequestsProvider.notifier).requestToJoin(code!);
      if (context.mounted) onAsked();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          "Join with a link",
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: context.spacing.space1),
        Text(
          full
              ? "You already wait for ${UserJoinRequests.mostPending} answers. "
                    "Take one back to ask somewhere else."
              : "Paste the link somebody sent you. Only the code works too.",
          style: Theme.of(context).textTheme.bodyMedium!
              .copyWith(color: Surface.secondaryForegroundOf(context)),
        ),
        SizedBox(height: context.spacing.space4),
        EditorTextField(
          controller: invite,
          autofocus: true,
          enabled: !full,
          // Whoever has the link can use it.
          entry: const TextEntry(hidden: true, suggestions: false),
          semanticLabel: "Invite link or code",
          look: FieldLook(
            hint: "Invite link or code",
            leading: const Icon(Icons.link_rounded),
            error: code == null && invite.text.trim().length > 3
                ? "There is no invite in this."
                : null,
          ),
          onSubmitted: (_) => asking.press(),
        ),
        SizedBox(height: context.spacing.space4),
        Button(
          label: "Ask to join",
          strength: ButtonStrength.solid,
          busyLabel: "Asking",
          controller: asking,
          onPressed: full || code == null ? null : ask,
        ),
      ],
    );
  }
}
