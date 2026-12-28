part of "route.dart";

/// The card of an organization with the ways to change its picture, for a page
/// that keeps the [picture] and the [name] itself.
///
/// It is made of the parts that make a new organization, so both offer the
/// same pictures.
class OrganizationLook extends HookWidget {
  const OrganizationLook({
    required this.identity,
    required this.name,
    required this.picture,
    required this.onPicture,
    super.key,
  });

  /// Decides how crooked the card lies, as on the page with all of them.
  final String identity;
  final String name;
  final String picture;

  /// Receives another picture, or null while none may be chosen.
  final ValueChanged<String>? onPicture;

  static const _cardWidth = 232.0;

  @override
  Widget build(BuildContext context) {
    final draft = _useDraft();
    final choose = useRef(onPicture)..value = onPicture;
    final shown = useRef(picture);

    // What the page holds is what the card shows, also when it is discarded.
    useEffect(() {
      shown.value = picture;
      if (draft.picture != picture) {
        draft.own.value = null;
        draft.drawn.value = picture;
      }
      return null;
    }, [draft, picture]);
    useEffect(() {
      void tell() {
        if (draft.picture == shown.value) return;
        shown.value = draft.picture;
        choose.value?.call(draft.picture);
      }

      draft.drawn.addListener(tell);
      draft.own.addListener(tell);
      return () {
        draft.drawn.removeListener(tell);
        draft.own.removeListener(tell);
      };
    }, [draft]);

    if (draft.placing.value case final placing?) {
      return _PlacePicture(
        draft: draft,
        picture: placing,
        beside: Button(label: "Back", onPressed: draft.stopPlacing),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: _cardWidth,
          height: _standingHeight,
          child: ExcludeSemantics(
            child: _TiltedCard(
              identity: identity,
              builder: (context, settled) => _OrganizationFace(
                identity: identity,
                name: name,
                logoUrl: picture,
                logo: (size) => _TurningPicture(
                  url: picture,
                  child: OrganizationLogo(
                    logoUrl: picture,
                    size: size,
                    borderRadius: size * 0.24,
                  ),
                ),
                settled: settled,
              ),
            ),
          ),
        ),
        SizedBox(height: context.spacing.space5),
        IgnorePointer(
          ignoring: onPicture == null,
          child: _PictureChoice(draft),
        ),
      ],
    );
  }
}
