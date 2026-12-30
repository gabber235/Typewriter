part of "settings.dart";

/// Where the card lies while it changes.
class _LookStage extends StatelessWidget {
  const _LookStage({required this.child});

  final Widget child;

  /// Keeps the buttons below the card together on a wide stage.
  static const _widest = 336.0;

  @override
  Widget build(BuildContext context) {
    // The picture field needs the width of a phone.
    final side = context.isMobile
        ? context.spacing.space3
        : context.spacing.space6;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.canvas,
        borderRadius: context.shapes.largeBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: side,
          vertical: context.spacing.space6,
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
}

class _NameField extends HookConsumerWidget {
  const _NameField({
    required this.id,
    required this.name,
    required this.enabled,
    required this.onApply,
  });

  final String id;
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
        if (context.mounted) glideToMiddle(context);
      });
      return null;
    }, [wrong != null]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: context.spacing.space4,
          children: [
            const SectionTitle(title: "Name"),
            Expanded(child: _SupportId(id)),
          ],
        ),
        SizedBox(height: context.spacing.space2),
        EditorTextField(
          text: name,
          enabled: enabled,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name",
          look: FieldLook(hint: "Name", help: needs, error: draft.nameRefusal),
          onChanged: ref.read(organizationDraftingProvider.notifier).rename,
          onSubmitted: (_) => onApply(),
        ),
        if (draft.pictureRefusal case final refusal?)
          FieldMessage(look: FieldLook(error: refusal)),
      ],
    );
  }
}
