part of "settings.dart";

/// Comes up over the page once something is drafted, and goes when it is
/// applied or discarded. Nothing on the page moves for it.
class _ApplyBar extends HookConsumerWidget {
  const _ApplyBar({required this.organization, required this.applying});

  final skir.Organization organization;
  final ButtonController applying;

  static const _takes = Duration(milliseconds: 260);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(organizationDraftingProvider);
    final changed = draft.changes(organization);
    final ready =
        changed &&
        draft.nameRefusal == null &&
        draft.pictureRefusal == null &&
        organizationNameNeeds(draft.nameOf(organization)) == null;
    useListenable(applying);

    Future<void> apply() async {
      final founder = ProviderScope.containerOf(context, listen: false);
      try {
        await tellingFailures(
          context,
          (_) => founder.applyDraft(organization),
          unsure: "It is not sure that this was applied. Try again.",
        );
      } on DraftRefusal {
        // The fields on the page tell it.
      }
    }

    final still = MediaQuery.disableAnimationsOf(context);
    final colors = context.colors;
    final spacing = context.spacing;

    return IgnorePointer(
      ignoring: !changed,
      child: ExcludeFocus(
        excluding: !changed,
        child: ExcludeSemantics(
          excluding: !changed,
          child: AnimatedSlide(
            offset: Offset(0, changed ? 0 : 1.6),
            duration: still ? Duration.zero : _takes,
            curve: changed ? Curves.easeOutBack : Curves.easeInCubic,
            child: AnimatedOpacity(
              opacity: changed ? 1 : 0,
              duration: _takes,
              child: Center(
                child: FloatsOver(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceRaised,
                      borderRadius: context.shapes.largeBorderRadius,
                      boxShadow: [
                        BoxShadow(
                          color: colors.shadow.withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Surface(
                      color: colors.surfaceRaised,
                      foreground: colors.contentPrimary,
                      secondaryForeground: colors.contentSecondary,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          spacing.space4,
                          spacing.space2,
                          spacing.space2,
                          spacing.space2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: spacing.space2,
                          children: [
                            Flexible(
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  context.isMobile
                                      ? "Only you see this"
                                      : "Only you see this so far",
                                  style: context.theme.textTheme.bodyMedium
                                      ?.copyWith(
                                        color: colors.contentSecondary,
                                      ),
                                ),
                              ),
                            ),
                            SizedBox(width: spacing.space2),
                            Button(
                              label: "Discard",
                              strength: ButtonStrength.plain,
                              onPressed: applying.running
                                  ? null
                                  : ref
                                        .read(
                                          organizationDraftingProvider.notifier,
                                        )
                                        .discard,
                            ),
                            Button(
                              label: "Apply",
                              busyLabel: "Applying",
                              strength: ButtonStrength.solid,
                              controller: applying,
                              onPressed: ready ? apply : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
