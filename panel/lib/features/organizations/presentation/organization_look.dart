part of "route.dart";

/// The card of an organization with the ways to change its [picture], for a
/// page that keeps the picture and the [name] itself.
class OrganizationLook extends StatelessWidget {
  const OrganizationLook({
    required this.identity,
    required this.name,
    required this.picture,
    this.enabled = true,
    super.key,
  });

  /// Decides how crooked the card lies, as on the page with all of them.
  final String identity;
  final String name;
  final PictureDraft picture;
  final bool enabled;

  static const _cardWidth = 232.0;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: _cardWidth,
        height: _standingHeight,
        child: _LookCard(identity: identity, name: name, picture: picture),
      ),
      SizedBox(height: context.spacing.space5),
      ExcludeInteraction(excluding: !enabled, child: PictureField(picture)),
    ],
  );
}

/// The card of an organization whose [picture] a person is choosing.
class _LookCard extends HookConsumerWidget {
  const _LookCard({
    required this.identity,
    required this.name,
    required this.picture,
  });

  final String identity;
  final String name;
  final PictureDraft picture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useListenable(picture);
    final color = switch (picture.own) {
      final own? => AsyncData(own.color),
      null => ref.watch(logoColorProvider(picture.address)),
    };
    return ExcludeSemantics(
      child: _TiltedCard(
        identity: identity,
        builder: (context, settled) => _OrganizationFace(
          identity: identity,
          name: name,
          color: color,
          logo: (size) => DraftLogo(picture, size: size),
          settled: settled,
        ),
      ),
    );
  }
}
