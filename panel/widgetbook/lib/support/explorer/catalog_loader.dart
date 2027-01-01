import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/data/authoring/catalog_reading.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Shows how far [reading] is, and then what [builder] makes of its catalog.
class CatalogLoader extends HookWidget {
  const CatalogLoader({
    required this.reading,
    required this.builder,
    super.key,
  });

  final CatalogReading reading;
  final Widget Function(PublishedCatalog published) builder;

  @override
  Widget build(BuildContext context) {
    useListenable(reading);
    useEffect(() {
      unawaited(reading.start());
      return null;
    }, [reading]);
    if (reading.failure case final failure?) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
    if (reading.catalog case final catalog?) return builder(catalog);
    return OutsidePanel(
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space6),
          child: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space4,
              children: [
                Text(
                  "Reading the catalog",
                  textAlign: TextAlign.center,
                  style: context.theme.textTheme.titleMedium,
                ),
                LinearProgressIndicator(
                  value: reading.done,
                  minHeight: 6,
                  color: context.colors.contentBrand,
                  backgroundColor: context.colors.divider,
                  borderRadius: context.shapes.smallBorderRadius,
                  semanticsLabel: "Reading the catalog",
                ),
                Text(
                  "Looks up where the panel shows each type and layout.",
                  textAlign: TextAlign.center,
                  style: context.theme.textTheme.bodyMedium?.copyWith(
                    color: context.colors.contentSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
