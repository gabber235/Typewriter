import "package:typewriter_panel/typewriter_panel.dart";

/// Makes retained conflict work and its shared resolution action visible.
final class AuthoringConflictNotice extends StatelessWidget {
  const AuthoringConflictNotice({
    required this.workspace,
    required this.group,
    this.onDiscard,
    super.key,
  });
  final RealmEditing workspace;
  final EditGroupId group;

  /// Lets go of the local changes without looking at the difference first.
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Admonition.warning(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space2,
        children: [
          Text(
            "Saved values changed",
            style: context.theme.textTheme.titleSmall,
          ),
          Text(
            "Someone else changed this at the same moment. Your changes are "
            "still here, so choose which values stay.",
            style: context.theme.textTheme.bodyMedium?.copyWith(
              color: DefaultTextStyle.of(context).style.color,
            ),
          ),
          Wrap(
            spacing: context.spacing.space2,
            runSpacing: context.spacing.space2,
            children: [
              Button(
                label: "Review changes",
                size: ButtonSize.small,
                onPressed: () => showAdvancedDialog<void>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text("Which one stays?"),
                    content: SizedBox(
                      width: 640,
                      child: SingleChildScrollView(
                        child: RealmEditingReview(
                          workspace: workspace,
                          id: group,
                          onResolved: () => Navigator.pop(dialogContext),
                        ),
                      ),
                    ),
                    actions: [
                      Button(
                        label: "Close",
                        strength: ButtonStrength.plain,
                        onPressed: () => Navigator.pop(dialogContext),
                      ),
                    ],
                  ),
                ),
              ),
              if (onDiscard != null)
                Button(
                  label: "Discard",
                  size: ButtonSize.small,
                  strength: ButtonStrength.plain,
                  onPressed: onDiscard,
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
