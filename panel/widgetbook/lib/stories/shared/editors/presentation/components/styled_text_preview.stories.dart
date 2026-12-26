import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(name: "Every style", type: StyledTextPreview)
Widget styledTextPreviewUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    const StyledTextPreview(
      runs: [
        StyledTextRun("Welcome aboard, "),
        StyledTextRun("Ann", color: Color(0xFFFFAA00), bold: true),
        StyledTextRun("!\nThe "),
        StyledTextRun("ferry", color: Color(0xFF55FFFF), italic: true),
        StyledTextRun(" leaves "),
        StyledTextRun("late", strikethrough: true),
        StyledTextRun(" "),
        StyledTextRun("soon", underlined: true),
        StyledTextRun(". Password: "),
        StyledTextRun("hidden", obfuscated: true),
        StyledTextRun(". Press "),
        StyledTextRun("key.jump", placeholder: true),
      ],
    ),
  ),
);
