import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/catalog_browser.dart";
import "package:widgetbook_workspace/support/explorer/catalog_lines.dart";
import "package:widgetbook_workspace/support/explorer/catalog_stage.dart";
import "package:widgetbook_workspace/support/explorer/part_outline.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Everything [published] holds in a list beside the running panel of a story,
/// which shows whatever is chosen there.
///
/// The list is a small panel stage of its own, so it has the keys and the look
/// of the panel without being in it. A person can hide it to give the panel the
/// whole window. In a narrow window either the list or the panel shows.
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

  /// Where the part is kept that a person was at, for when the story starts
  /// again.
  static const _kept = "chosen part of the catalog";

  /// The part a person was at, or else a whole page, which tells the most.
  static PublishedPart _firstOf(
    BuildContext context,
    PublishedCatalog published,
  ) {
    final kept = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _kept);
    return published.parts.firstWhereOrNull((part) => part.key == kept) ??
        published.parts.firstWhere(
          (part) =>
              part is PublishedLook &&
              part.role == skir.PresentationRole.workspace &&
              part.example is ShownPart,
          orElse: () => published.parts.first,
        );
  }

  /// Gives [node] the keyboard after this frame. What is still hidden cannot take
  /// it yet.
  static void _focusNext(BuildContext context, FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) node.requestFocus();
      });

  @override
  Widget build(BuildContext context) {
    final chosen = useValueNotifier(_firstOf(context, published), [published]);
    final content = useValueNotifier(PartContent.example);
    // Whether the list shows.
    final listed = useState(true);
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
          // A hidden list has no use for it.
          browsing.value = !toPanel && listed.value;
          // A choice below the list keeps the keyboard it already has.
          if (browsing.value && !(list.enclosingScope?.hasFocus ?? false)) {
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
      listed.value = true;
      await show();
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) unawaited(show());
      });
      return null;
    }, [stage]);

    final back = useFocusNode(debugLabel: "Back to the catalog");
    void showList() {
      listed.value = true;
      browsing.value = true;
      _focusNext(context, list);
    }

    // With [toPanel] the panel opens something that takes the keyboard.
    void hideList({bool toPanel = false}) {
      listed.value = false;
      browsing.value = false;
      if (!toPanel) _focusNext(context, back);
    }

    // The same tree at every width and with the list hidden. Each of the two is
    // a running panel, which ends when it leaves the tree.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final browserWidth = _browserWidthOf(context);
          final beside = size.width >= browserWidth + _panelWidth;
          final start = beside && listed.value ? browserWidth : 0.0;
          return Stack(
            children: [
              Positioned.fill(
                left: start,
                child: Offstage(
                  offstage: listed.value && !beside,
                  child: Column(
                    children: [
                      Offstage(
                        offstage: listed.value,
                        child: ExcludeFocus(
                          excluding: listed.value,
                          child: _BackToCatalog(
                            chosen: chosen,
                            focusNode: back,
                            onPressed: showList,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Listener(
                          onPointerDown: (event) {
                            // What the explorer presses itself leaves the
                            // keyboard alone.
                            if (!PressedAtStart.made(event)) {
                              browsing.value = false;
                            }
                          },
                          child: ExcludeFocus(
                            excluding: browsing.value,
                            child: _Window(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  run.panel,
                                  PartOutline(stage.opened),
                                  CatalogNotice(chosen, stage.opened),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: beside ? browserWidth : size.width,
                child: Offstage(
                  offstage: !listed.value,
                  child: ExcludeFocus(
                    excluding: !listed.value,
                    child: _Window(
                      child: PanelStage.world(
                        browserWorld,
                        at: PanelLocation.component(
                          _Browser(
                            published: published,
                            stage: stage,
                            chosen: chosen,
                            content: content,
                            focusNode: list,
                            onShow: () {
                              PageStorage.maybeOf(context)?.writeState(
                                context,
                                chosen.value.key,
                                identifier: _kept,
                              );
                              unawaited(show());
                            },
                            onStartOver: run.restart,
                            beside: beside,
                            onLeave: hideList,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Gives [child] a window as large as its place.
class _Window extends StatelessWidget {
  const _Window({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: constraints.biggest),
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
    required this.beside,
    required this.onShow,
    required this.onLeave,
    required this.onStartOver,
  });

  final PublishedCatalog published;
  final CatalogStage stage;
  final ValueNotifier<PublishedPart> chosen;
  final ValueNotifier<PartContent> content;
  final FocusNode focusNode;

  /// Whether the panel shows too.
  final bool beside;
  final VoidCallback onShow;

  /// Leaves the whole window to the panel.
  final void Function({bool toPanel}) onLeave;

  /// Takes away everything a person made or changed.
  final VoidCallback onStartOver;

  @override
  Widget build(BuildContext context) {
    final part = useValueListenable(chosen);
    final shown = stage.contentFor(part, useValueListenable(content));
    final opened = useValueListenable(stage.opened);
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: beside
              ? BorderDirectional(
                  end: BorderSide(color: context.colors.divider),
                )
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space3,
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: context.spacing.space1,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SectionTitle(title: "Catalog"),
                          Text(
                            "${published.parts.length} types and layouts",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.theme.textTheme.bodySmall?.copyWith(
                              color: context.colors.contentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Button.icon(
                      label: "Start over",
                      tooltip:
                          "Start over with the example content, without what "
                          "was made or changed here",
                      icon: const Icon(Icons.restart_alt_rounded),
                      size: ButtonSize.small,
                      onPressed: onStartOver,
                    ),
                    if (beside)
                      Button.icon(
                        label: "Hide the list",
                        icon: const Icon(
                          Icons.keyboard_double_arrow_left_rounded,
                        ),
                        size: ButtonSize.small,
                        onPressed: onLeave,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: CatalogBrowser(
                  parts: published.parts,
                  chosen: part,
                  focusNode: focusNode,
                  onChosen: (next) {
                    if (next.key == part.key) return;
                    chosen.value = next;
                    // Only a person who asks for it makes something, never a
                    // walk.
                    content.value = PartContent.example;
                    onShow();
                  },
                ),
              ),
              _Chosen(
                part: part,
                where:
                    opened != null && opened.at != null && opened.part == part
                    ? opened.where
                    : null,
                contents: [
                  for (final it in PartContent.values)
                    Choice(
                      value: it,
                      label: it.label,
                      enabled: stage.contentsOf(part).contains(it),
                      note: stage.noteOf(part, it),
                    ),
                ],
                content: stage.contentsOf(part).contains(shown) ? shown : null,
                onContent: (next) {
                  content.value = next;
                  onShow();
                  if (next == PartContent.own && !beside) {
                    onLeave(toPanel: true);
                  }
                },
              ),
              if (!beside)
                Button(
                  label: "Open",
                  icon: const Icon(Icons.open_in_full_rounded),
                  // Its outline went by while the list covered the panel.
                  onPressed: () {
                    onLeave();
                    onShow();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the chosen part is, and the content it shows with.
class _Chosen extends StatelessWidget {
  const _Chosen({
    required this.part,
    required this.where,
    required this.contents,
    required this.content,
    required this.onContent,
  });

  final PublishedPart part;

  /// The content it shows with now, or null while it does not show.
  final String? where;
  final List<Choice<PartContent>> contents;
  final PartContent? content;
  final ValueChanged<PartContent> onContent;

  /// So the list above keeps its height from one part to the next.
  static const _lines = 3;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final quiet = texts.bodySmall?.copyWith(
      color: context.colors.contentSecondary,
    );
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
              SizedBox(
                height: ButtonSize.small.height,
                child: Row(
                  spacing: context.spacing.space2,
                  children: [
                    Expanded(child: SectionTitle(title: part.name)),
                    if (part case PublishedLook(:final declared))
                      Button.icon(
                        label: "Copy where its code is",
                        tooltip: "Copy where its code is: $declared",
                        icon: const Icon(Icons.code_rounded),
                        size: ButtonSize.small,
                        onPressed: () async {
                          final teller = Teller.of(context);
                          await Clipboard.setData(
                            ClipboardData(text: declared),
                          );
                          teller.done("Copied $declared");
                        },
                      ),
                  ],
                ),
              ),
              Text(
                "${part.kind} · ${part.source.title}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
              SizedBox(height: context.spacing.space2),
              Tooltip(
                message: part.about,
                excludeFromSemantics: true,
                child: SizedBox(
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
              ),
              SizedBox(height: context.spacing.space2),
              Text(
                where == null ? "" : "Shown with $where",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
              SizedBox(height: context.spacing.space3),
              FittingChoices(
                semanticLabel: "Shown with",
                choices: contents,
                selected: content,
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
  final ValueListenable<OpenedPart?> opened;

  @override
  Widget build(BuildContext context) {
    final part = useValueListenable(chosen);
    final opened = useValueListenable(this.opened);
    final reason = switch (part.example) {
      UnseenPart(:final reason) => reason,
      _ when opened != null && opened.part == part && opened.at == null =>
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
  const _BackToCatalog({
    required this.chosen,
    required this.focusNode,
    required this.onPressed,
  });

  final ValueNotifier<PublishedPart> chosen;
  final FocusNode focusNode;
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
              focusNode: focusNode,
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
