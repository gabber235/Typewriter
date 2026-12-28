part of "settings.dart";

/// Where the card lies while it changes.
class _LookStage extends StatelessWidget {
  const _LookStage({required this.child});

  final Widget child;

  /// Keeps the buttons below the card together on a wide stage.
  static const _widest = 336.0;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.canvas,
      borderRadius: context.shapes.largeBorderRadius,
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.space6,
        context.spacing.space8,
        context.spacing.space6,
        context.spacing.space6,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _widest),
          child: child,
        ),
      ),
    ),
  );
}

class _NameField extends HookConsumerWidget {
  const _NameField({
    required this.name,
    required this.enabled,
    required this.onApply,
  });

  final String name;
  final bool enabled;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(organizationDraftingProvider);
    final needs = organizationNameNeeds(name);
    final wrong = needs ?? draft.nameRefusal ?? draft.pictureRefusal;
    // The bar floats over the page, and on a phone it would cover this.
    useEffect(() {
      if (wrong == null) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(
          Scrollable.ensureVisible(
            context,
            alignment: 0.2,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      });
      return null;
    }, [wrong != null]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: "Name"),
        SizedBox(height: context.spacing.space2),
        EditorTextField(
          text: name,
          enabled: enabled,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name",
          look: FieldLook(
            hint: "Name",
            help: needs ?? "Everyone in the organization sees it.",
            error: draft.nameRefusal,
          ),
          onChanged: ref.read(organizationDraftingProvider.notifier).rename,
          onSubmitted: (_) => onApply(),
        ),
        if (draft.pictureRefusal case final refusal?)
          FieldMessage(look: FieldLook(error: refusal)),
      ],
    );
  }
}
