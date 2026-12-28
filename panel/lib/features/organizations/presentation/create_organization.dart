part of "route.dart";

/// The organization a person is making: its name and its picture. Whatever
/// shows a part of it shares this one.
class _Draft {
  final name = TextEditingController();
  final picture = PictureDraft();

  late final changes = Listenable.merge([name, picture]);

  /// Begins anew, for the next organization.
  void restart() {
    name.clear();
    picture.restart();
  }

  void dispose() {
    name.dispose();
    picture.dispose();
  }
}

_Draft _useDraft() {
  final draft = useMemoized(_Draft.new);
  useEffect(() => draft.dispose, [draft]);
  useListenable(draft.changes);
  return draft;
}

/// Makes a new organization in a popup or sheet, with its card above it.
class _CreateCard extends HookWidget {
  const _CreateCard({required this.onCreated});

  final ValueChanged<skir.RecordId> onCreated;

  @override
  Widget build(BuildContext context) {
    final draft = _useDraft();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PieceOfPage(
          child: SizedBox(
            width: 212,
            height: _standingHeight,
            child: _DraftCard(draft),
          ),
        ),
        SizedBox(height: context.spacing.space4),
        _DraftForm(draft: draft, onCreated: onCreated),
      ],
    );
  }
}

/// The card the organization is going to have.
class _DraftCard extends ConsumerWidget {
  const _DraftCard(this.draft);

  final _Draft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: draft.changes,
    builder: (context, _) => ExcludeSemantics(
      child: _TiltedCard(
        identity: "new",
        builder: (context, settled) => _OrganizationFace(
          identity: "new",
          name: draft.name.text.isEmpty
              ? "Your organization"
              : draft.name.text.formatted,
          color: switch (draft.picture.own) {
            final own? => AsyncData(own.color),
            null => ref.watch(logoColorProvider(draft.picture.address)),
          },
          logo: (size) => DraftLogo(draft.picture, size: size),
          settled: settled,
        ),
      ),
    ),
  );
}

/// Names the [draft], picks its picture and makes it.
class _DraftForm extends HookConsumerWidget {
  const _DraftForm({
    required this.draft,
    required this.onCreated,
    this.onDragged,
  });

  final _Draft draft;
  final ValueChanged<skir.RecordId> onCreated;

  /// See [PictureField.onDragged].
  final ValueChanged<bool>? onDragged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creating = useButtonController();
    final needs = organizationNameNeeds(draft.name.text);
    final naming = useInputFieldController(
      inputDebugLabel: "Name of the organization",
    );
    useEffect(() {
      // After whatever brings the form here gave the keyboard to its first
      // button.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) naming.inputFocusNode.requestFocus();
      });
      return null;
    }, const []);

    Future<void> create() async {
      final organizations = ref.read(organizationsProvider.notifier);
      final pictures = ref.read(ownPicturesProvider);
      final name = draft.name.text;
      final id = await tellingFailures(
        context,
        (told) async => organizations.createOrganization(
          name: name,
          logoUrl: await draft.picture.store(pictures),
          told: told,
        ),
        unsure:
            "No answer came. Look whether ${name.formatted} is there before "
            "you create it again.",
      );
      if (context.mounted) onCreated(id);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PictureField(draft.picture, onDragged: onDragged),
        SizedBox(height: context.spacing.space5),
        EditorTextField(
          controller: draft.name,
          inputFieldController: naming,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name",
          semanticHint: needs ?? _nameStays,
          look: const FieldLook(hint: "Name"),
          onSubmitted: (_) => creating.press(),
        ),
        _SteadyHelp(
          needs ?? _nameStays,
          others: const [organizationNameRule, _nameStays],
        ),
        SizedBox(height: context.spacing.space4),
        Button(
          label: "Create",
          strength: ButtonStrength.solid,
          size: ButtonSize.large,
          busyLabel: "Creating",
          controller: creating,
          onPressed: needs == null ? create : null,
        ),
      ],
    );
  }

  static const _nameStays = "You cannot rename it later yet.";
}

/// The help below a field, with the room that the longest of it and [others]
/// takes. Nothing below it moves when it says something else.
class _SteadyHelp extends StatelessWidget {
  const _SteadyHelp(this.help, {required this.others});

  final String help;
  final List<String> others;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      children: [
        for (final other in others)
          Visibility.maintain(
            visible: false,
            child: FieldMessage(look: FieldLook(help: other)),
          ),
        FieldMessage(look: FieldLook(help: help)),
      ],
    ),
  );
}

/// A little of the page the card is going to lie on.
class _PieceOfPage extends StatelessWidget {
  const _PieceOfPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(_TiltedCard.radius),
    child: ColoredBox(
      color: context.colors.canvas,
      child: _Dotted(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: context.spacing.space5),
          child: Center(child: child),
        ),
      ),
    ),
  );
}
