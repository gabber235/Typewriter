import "package:typewriter_panel/typewriter_panel.dart";

/// Renders an organization logo with a stable placeholder recovery path.
///
/// Network failures and absent URLs are intentionally presentation failures. The
/// organization projection remains intact while the widget falls back to the
/// business icon, preventing a broken image from disrupting navigation.
class OrganizationLogo extends HookWidget {
  const OrganizationLogo({
    super.key,
    this.logoUrl,
    this.size = 40,
    this.borderRadius = 8,
  });
  final String? logoUrl;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final url = logoUrl ?? "";
    // A picture that holds itself would otherwise be read again every time.
    final pixels = size * MediaQuery.devicePixelRatioOf(context);
    final picture = useMemoized(
      () => organizationPicture(url, pixels: pixels),
      [url, pixels],
    );
    if (Shimmer.shapesOnly(context)) {
      return Bone(
        radius: borderRadius,
        child: SizedBox.square(dimension: size),
      );
    }
    if (url.isEmpty) {
      return _buildPlaceholder(context);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image(
        image: picture,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          debugPrint(error.toString());
          return _buildPlaceholder(context);
        },
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;

    return Surface(
      color: color,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: Icon(
          Icons.business,
          size: size * 0.6,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
