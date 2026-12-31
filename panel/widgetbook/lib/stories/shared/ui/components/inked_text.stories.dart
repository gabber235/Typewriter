import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What nobody watching your screen should read: join codes and email
/// addresses. Press one to wipe its ink away, and again to cover it. After half
/// a minute it covers itself. Copying works either way.
@widgetbook.UseCase(
  name: "Hidden text",
  type: HiddenText,
  path: "Building blocks/Messages",
)
Widget hiddenTextUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Hidden()));

class _Hidden extends StatelessWidget {
  const _Hidden();

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    Widget named(String name, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space1,
      children: [
        Text(
          name,
          style: texts.labelMedium?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
        child,
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space6,
      children: [
        named(
          "Join code",
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: context.spacing.space2,
            children: [
              Flexible(
                child: HiddenText(
                  "q7Lm2xKe9Rz4",
                  what: "join code",
                  prefix: joinCodeUrlPrefix,
                  style: texts.bodyMedium!.technical,
                ),
              ),
              Button(
                label: "Copy",
                icon: const Icones(MaterialSymbols.content_copy_rounded),
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                doneLabel: "Copied",
                onPressed: () => Clipboard.setData(
                  const ClipboardData(text: "${joinCodeUrlPrefix}q7Lm2xKe9Rz4"),
                ),
              ),
            ],
          ),
        ),
        named(
          "Email address",
          HiddenText(
            "ada@typewriter.example",
            what: "email address",
            style: texts.bodyMedium,
          ),
        ),
      ],
    );
  }
}
