import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/authored_resource_editor.stories.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(name: "Creation type picker", type: AuthoredResourceEditor)
Widget authoredTypePickerUseCase(BuildContext context) {
  return Story(const [], at: PanelLocation.component(const _PagePicker()));
}

@widgetbook.UseCase(name: "Any type picker", type: AuthoredResourceEditor)
Widget typeUsePickerUseCase(BuildContext context) =>
    Story(const [], at: PanelLocation.component(const _AnyTypePicker()));

/// Asks for any type as soon as it shows, the way the type of an input is
/// chosen.
class _AnyTypePicker extends HookWidget {
  const _AnyTypePicker();

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(
          showTypeUsePicker(
            context,
            title: "Choose a type",
            catalog: messageFixture().catalog,
          ),
        );
      });
      return null;
    }, const []);
    return const SizedBox.shrink();
  }
}

/// Asks for the concrete page type of a new page as soon as it shows, the
/// way creating a page asks.
class _PagePicker extends HookWidget {
  const _PagePicker();

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      final message = messageFixture();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(
          showCreationConcreteTypePicker(
            context,
            expected: skir.TypeSelection(
              definition: message.page,
              arguments: const [],
            ),
            catalog: message.catalog,
          ),
        );
      });
      return null;
    }, const []);
    return const SizedBox.shrink();
  }
}
