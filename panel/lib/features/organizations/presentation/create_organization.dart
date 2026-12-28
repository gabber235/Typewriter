part of "route.dart";

/// Makes a new organization, and shows its card while a person thinks of a
/// name.
class _CreateCard extends HookConsumerWidget {
  const _CreateCard({required this.onCreated});

  final ValueChanged<skir.RecordId> onCreated;

  static String _anySeed() => Random().nextInt(1000000).toString();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = useTextEditingController();
    final creating = useButtonController();
    final picture = useState(generateOrganizationIconUrl(_anySeed()));
    useListenable(name);
    final needs = organizationNameNeeds(name.text);

    // The old one stays until the new one is there, so nothing blinks.
    Future<void> another() async {
      final next = generateOrganizationIconUrl(_anySeed());
      await precacheImage(NetworkImage(next), context, onError: (_, _) {});
      if (context.mounted) picture.value = next;
    }

    Future<void> create() async {
      final id = await ref
          .read(organizationsProvider.notifier)
          .createOrganization(name: name.text, logoUrl: picture.value);
      if (context.mounted) onCreated(id);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: _PieceOfPage(
            child: SizedBox(
              width: 212,
              height: _standingHeight,
              child: _TiltedCard(
                identity: "new",
                builder: (context, settled) => _OrganizationFace(
                  identity: "new",
                  name: name.text.isEmpty
                      ? "Your organization"
                      : name.text.formatted,
                  logoUrl: picture.value,
                  logo: (size) => _TurningPicture(
                    url: picture.value,
                    child: OrganizationLogo(
                      logoUrl: picture.value,
                      size: size,
                      borderRadius: size * 0.24,
                    ),
                  ),
                  settled: settled,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: context.spacing.space2),
        Center(
          child: Button(
            label: "Another picture",
            icon: const Icon(Icons.casino_outlined),
            strength: ButtonStrength.plain,
            size: ButtonSize.small,
            onPressed: another,
          ),
        ),
        SizedBox(height: context.spacing.space3),
        EditorTextField(
          controller: name,
          autofocus: true,
          entry: TextEntry(
            suggestions: false,
            formatters: identifierInputFormatters,
          ),
          semanticLabel: "Name",
          look: FieldLook(
            hint: "Name",
            help: needs ?? "People will see ${name.text.formatted}.",
          ),
          onSubmitted: (_) => creating.press(),
        ),
        SizedBox(height: context.spacing.space4),
        Button(
          label: "Create",
          strength: ButtonStrength.solid,
          busyLabel: "Creating",
          controller: creating,
          onPressed: needs == null ? create : null,
        ),
      ],
    );
  }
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

/// Turns one picture over into the next.
class _TurningPicture extends StatelessWidget {
  const _TurningPicture({required this.url, required this.child});

  final String url;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 460),
    switchInCurve: const Interval(0.35, 1, curve: Curves.easeOutBack),
    switchOutCurve: const Interval(0.65, 1, curve: Curves.easeIn),
    transitionBuilder: (child, turn) => AnimatedBuilder(
      animation: turn,
      child: child,
      builder: (context, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..rotateZ(0.5 * (1 - turn.value))
          ..scaleByDouble(max(0, turn.value), max(0, turn.value), 1, 1),
        child: child,
      ),
    ),
    child: KeyedSubtree(key: ValueKey(url), child: child),
  );
}
