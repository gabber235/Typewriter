import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/catalog_browser.dart";
import "package:widgetbook_workspace/support/explorer/catalog_lines.dart";
import "package:widgetbook_workspace/support/explorer/catalog_stage.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Everything [published] holds in a list beside the running panel of a story,
/// which shows whatever is chosen there.
///
/// The list is a small panel stage of its own, so it has the keys and the look
/// of the panel without being in it. In a narrow window either the list or the
/// panel shows.
class CatalogExplorer extends HookWidget {
  const CatalogExplorer({
    required this.run,
    required this.published,
    required this.scope,
    super.key,
  });

  final StoryRun run;
  final PublishedCatalog published;
  final AuthoringScope scope;

  static const _browserWidth = 320.0;

  /// The narrowest panel that has room for the list beside it.
  static const _panelWidth = 640.0;

  /// The list needs more room for larger text.
  static double _browserWidthOf(BuildContext context) =>
      MediaQuery.textScalerOf(context)
          .scale(_browserWidth)
          .clamp(_browserWidth, _browserWidth * 1.75);

  /// The layout of a whole page tells the most, so one of those comes first.
  static PublishedPart _firstOf(PublishedCatalog published) =>
      published.parts.firstWhere(
        (part) =>
            part is PublishedLook &&
            part.role == skir.PresentationRole.workspace &&
            part.example is ShownPart,
        orElse: () => published.parts.first,
      );

  @override
  Widget build(BuildContext context) {
    final chosen = useValueNotifier(_firstOf(published), [published]);
    final content = useValueNotifier(PartContent.example);
    final reading = useState(true);
    final list = useFocusNode(debugLabel: "Catalog");
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final browserWorld = useMemoized(() => World.build([if (isDark) dark]), [
      isDark,
    ]);

    // The panel asks for the keyboard whenever another page opens. It gets it
    // once the person looking goes into it.
    final browsing = useState(true);
    useEffect(() {
      void moved() {
        if (list.hasFocus) browsing.value = true;
      }

      list.addListener(moved);
      return () => list.removeListener(moved);
    }, [list]);

    final stage = useMemoized(
      () => CatalogStage(
        run,
        published,
        scope,
        onKeyboard: ({required toPanel}) {
          browsing.value = !toPanel;
          // A choice below the list keeps the keyboard it already has.
          if (!toPanel && !(list.enclosingScope?.hasFocus ?? false)) {
            list.requestFocus();
          }
        },
      ),
      [run.world, published],
    );
    useEffect(() => stage.stop, [stage]);

    Future<void> show() async {
      final part = chosen.value;
      final there = await stage.show(
        part,
        stage.contentFor(part, content.value),
      );
      if (there || !context.mounted) return;
      // The person left without making anything.
      content.value = PartContent.example;
      reading.value = true;
      await show();
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) unawaited(show());
      });
      return null;
    }, [stage]);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final browserWidth = _browserWidthOf(context);
          final beside = constraints.maxWidth >= browserWidth + _panelWidth;
          final size = constraints.biggest;
          final browser = PanelStage.world(
            browserWorld,
            at: PanelLocation.component(
              _Browser(
                published: published,
                stage: stage,
                chosen: chosen,
                content: content,
                focusNode: list,
                onShow: () => unawaited(show()),
                onOpen: beside ? null : () => reading.value = false,
              ),
            ),
          );
          final panel = Listener(
            onPointerDown: (event) {
              // What the explorer presses itself leaves the keyboard alone.
              if (!PressedAtStart.made(event)) browsing.value = false;
            },
            child: ExcludeFocus(
              excluding: browsing.value,
              child: Stack(
                fit: StackFit.expand,
                children: [run.panel, CatalogNotice(chosen, stage.opened)],
              ),
            ),
          );
          if (beside) {
            return Row(
              children: [
                _Sized(
                  key: const ValueKey("browser"),
                  size: Size(browserWidth, size.height),
                  child: browser,
                ),
                _Sized(
                  key: const ValueKey("panel"),
                  size: Size(size.width - browserWidth, size.height),
                  child: panel,
                ),
              ],
            );
          }
          return Stack(
            children: [
              Offstage(
                offstage: reading.value,
                child: Column(
                  children: [
                    _BackToCatalog(
                      chosen: chosen,
                      onPressed: () {
                        reading.value = true;
                        browsing.value = true;
                      },
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => _Sized(
                          key: const ValueKey("panel"),
                          size: constraints.biggest,
                          child: panel,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Offstage(
                offstage: !reading.value,
                child: _Sized(
                  key: const ValueKey("browser"),
                  size: size,
                  child: browser,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Gives [child] a window of [size].
class _Sized extends StatelessWidget {
  const _Sized({required this.size, required this.child, super.key});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(size: size),
      child: ClipRect(child: child),
    ),
  );
}

/// The list with what is chosen in it below.
class _Browser extends HookWidget {
  const _Browser({
    required this.published,
    required this.stage,
    required this.chosen,
    required this.content,
    required this.focusNode,
    required this.onShow,
    required this.onOpen,
  });

  final PublishedCatalog published;
  final CatalogStage stage;
  final ValueNotifier<PublishedPart> chosen;
  final ValueNotifier<PartContent> content;
  final FocusNode focusNode;
  final VoidCallback onShow;

  /// Leaves the list for the panel, or null while both show.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final part = useValueListenable(chosen);
    final shown = stage.contentFor(part, useValueListenable(content));
    return SizedBox.expand(
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.spacing.space3,
          children: [
            Expanded(
              child: CatalogBrowser(
                parts: published.parts,
                chosen: part,
                focusNode: focusNode,
                onChosen: (next) {
                  if (next.key == part.key) return;
                  chosen.value = next;
                  // Only a person who asks for it makes something, never a walk.
                  content.value = PartContent.example;
                  onShow();
                },
              ),
            ),
            _Chosen(
              part: part,
              contents: stage.contentsOf(part),
              whyNot: stage.whyNot(part),
              content: shown,
              onContent: (next) {
                content.value = next;
                onShow();
                if (next == PartContent.own) onOpen?.call();
              },
            ),
            if (onOpen case final open?)
              Button(
                label: "Open",
                icon: const Icon(Icons.open_in_full_rounded),
                onPressed: open,
              ),
          ],
        ),
      ),
    );
  }
}

/// What the chosen part is, and the content it shows with.
class _Chosen extends StatelessWidget {
  const _Chosen({
    required this.part,
    required this.contents,
    required this.whyNot,
    required this.content,
    required this.onContent,
  });

  final PublishedPart part;
  final Set<PartContent> contents;

  /// Why it does not show with the other contents.
  final String whyNot;
  final PartContent content;
  final ValueChanged<PartContent> onContent;

  /// So the list above keeps its height from one part to the next.
  static const _lines = 3;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final quiet = context.colors.contentSecondary;
    return Surface(
      color: context.colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: context.shapes.largeBorderRadius,
        ),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(title: part.name),
              Text(
                [
                  switch (part) {
                    PublishedLook(:final role) => role.title,
                    PublishedTypePart(:final family) => family,
                  },
                  part.source.title,
                ].join(" · "),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.bodySmall?.copyWith(color: quiet),
              ),
              SizedBox(height: context.spacing.space2),
              SizedBox(
                height:
                    _lines *
                    MediaQuery.textScalerOf(context).scale(
                      texts.bodySmall!.fontSize! * texts.bodySmall!.height!,
                    ),
                child: Text(
                  part.about,
                  maxLines: _lines,
                  overflow: TextOverflow.ellipsis,
                  style: texts.bodySmall,
                ),
              ),
              SizedBox(height: context.spacing.space3),
              FittingChoices(
                semanticLabel: "Shown with",
                choices: [
                  for (final it in PartContent.values)
                    Choice(
                      value: it,
                      label: it.label,
                      enabled: contents.contains(it),
                      note: whyNot,
                    ),
                ],
                selected: contents.contains(content) ? content : null,
                onSelected: onContent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Covers the panel while the [chosen] part cannot be shown, and says why. A
/// part that was [opened] without showing is covered too, so nothing else passes
/// for it.
class CatalogNotice extends HookWidget {
  const CatalogNotice(this.chosen, this.opened, {super.key});

  final ValueNotifier<PublishedPart> chosen;
  final ValueListenable<({PublishedPart part, bool there})?> opened;

  @override
  Widget build(BuildContext context) {
    final part = useValueListenable(chosen);
    final opened = useValueListenable(this.opened);
    final reason = switch (part.example) {
      UnseenPart(:final reason) => reason,
      _ when opened != null && opened.part == part && !opened.there =>
        "The panel opened the place it is in, but does not draw it there.",
      _ => null,
    };
    if (reason != null) {
      return OutsidePanel(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: context.spacing.space3,
                children: [
                  Icon(
                    Icons.visibility_off_rounded,
                    size: 32,
                    color: context.colors.contentSecondary,
                  ),
                  Text(
                    "${part.name} cannot be shown",
                    textAlign: TextAlign.center,
                    style: context.theme.textTheme.titleMedium,
                  ),
                  Text(
                    reason,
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
    return const SizedBox.shrink();
  }
}

/// The way back to the list where it has no room beside the panel.
class _BackToCatalog extends HookWidget {
  const _BackToCatalog({required this.chosen, required this.onPressed});

  final ValueNotifier<PublishedPart> chosen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final part = useValueListenable(chosen);
    return OutsidePanel(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.spacing.space2,
          context.spacing.space2,
          context.spacing.space3,
          0,
        ),
        child: Row(
          spacing: context.spacing.space2,
          children: [
            Button(
              label: "Catalog",
              icon: const Icon(Icons.arrow_back_rounded),
              strength: ButtonStrength.plain,
              size: ButtonSize.small,
              onPressed: onPressed,
            ),
            Expanded(
              child: Text(
                part.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: context.theme.textTheme.labelLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
