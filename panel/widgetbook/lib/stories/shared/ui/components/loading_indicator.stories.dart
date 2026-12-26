import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What stands in for content that is still loading: a [LoadingIndicator] that
/// says what it waits for, or shimmering boxes in the shape of the content.
@widgetbook.UseCase(
  name: "Loading placeholders",
  type: LoadingIndicator,
  path: "Building blocks/Loading, empty and error",
)
Widget loadingIndicatorUseCase(BuildContext context) {
  final kind = context.knobs.object.segmented(
    label: "Kind",
    options: const ["Indicator", "Shimmer"],
    initialOption: "Indicator",
  );
  return Story(
    const [],
    at: PanelLocation.component(
      kind == "Indicator"
          ? const LoadingIndicator(message: "Loading services")
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                ShimmerBox.rectangle(width: 200, height: 40),
                ShimmerBox.rectangle(width: 360, height: 20),
                ShimmerBox.rectangle(width: 280, height: 20),
              ],
            ),
    ),
  );
}
