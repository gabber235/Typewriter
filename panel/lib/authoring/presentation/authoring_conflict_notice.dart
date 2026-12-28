import "package:typewriter_panel/typewriter_panel.dart";

/// Makes retained conflict work and its shared resolution action visible.
final class AuthoringConflictNotice extends StatelessWidget {
  const AuthoringConflictNotice({
    required this.workspace,
    required this.group,
    super.key,
  });
  final RealmEditing workspace;
  final EditGroupId group;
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
          const Text("Your changes are still here. Choose which values stay."),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Button(
              label: "Review changes",
              size: ButtonSize.small,
              onPressed: () => showAdvancedDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text("Review changes"),
                  content: SizedBox(
                    width: 560,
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
          ),
        ],
      ),
    ),
  );
}
