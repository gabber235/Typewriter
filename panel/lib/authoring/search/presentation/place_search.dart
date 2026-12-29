import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The search of one [place], whose results are the things that stand there.
PaletteRequest<void> placeSearchRequest(
  AuthoringScope scope,
  SearchPlace place,
) => PaletteRequest(
  hint: "Find here",
  contributionBuilder: (ref) => SearchContribution(
    session: SearchSession(
      source: RealmAuthoringSearchSource(
        ref: ref,
        organizationId: scope.organizationId,
        realmId: scope.realmId,
        place: place,
      ).debounced(100.ms),
      interaction: SearchInteraction(
        activation: SearchActivation.command(
          resolve: (_) => null,
          dependencies: const [],
        ),
        selectionMode: SearchSelectionMode.single,
      ),
    ),
  ),
);

/// Which resources the search of [session] leaves, or null while it asks for
/// nothing. What was found last stays until there is another answer.
Set<skir.ResourceId>? useFoundResources(PaletteSession session) {
  useListenable(session);
  final found = useRef<Set<skir.ResourceId>?>(null);
  final controller = session.step.controller;
  final asks = controller.query.trim().isNotEmpty;
  final missing = asks ? _gapsIn(controller.shownNodes).join(" ") : "";
  useEffect(() {
    // The place shows everything that was found, not only what is in sight.
    if (missing.isNotEmpty) controller.showRows(missing.split(" ").toSet());
    return null;
  }, [controller, missing]);
  if (!asks) return found.value = null;
  if (controller.snapshot.status == SearchSourceStatus.ready) {
    found.value = {
      for (final result in controller.visibleResults)
        if (result.payload case AuthoringSearchResultPayload(:final id)) id,
    };
  }
  return found.value;
}

Iterable<String> _gapsIn(List<SearchNode> nodes) sync* {
  for (final node in nodes) {
    switch (node) {
      case SearchGapNode(:final id):
        yield id;
      case SearchSectionNode(:final children):
        yield* _gapsIn(children);
      case SearchResultNode():
    }
  }
}

/// The search bar of a page, whose results are what the page shows.
///
/// It is the same search as everywhere, with the filters in it. Those that can
/// be added stand below it while a person is in it.
class PlaceSearchField extends HookWidget {
  const PlaceSearchField({required this.session, super.key});

  final PaletteSession session;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    final popup = useMemoized(AnchoredPopupController.new);
    useEffect(() => popup.dispose, [popup]);
    final focused = useListenableSelector(
      session.queryField.surroundingFocusNode,
      () => session.queryField.surroundingFocusNode.hasFocus,
    );
    final offers =
        focused && (session.filters.isNotEmpty || session.choices != null);
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        offers
            ? popup.openFocused()
            : popup.close(reason: PopupCloseReason.navigated);
      });
      return null;
    }, [popup, offers]);
    return PaletteKeys(
      session: session,
      child: PaletteTraversal(
        child: LayoutBuilder(
          builder: (context, constraints) => AnchoredPopup(
            controller: popup,
            previews: false,
            takesFocus: false,
            offset: const Offset(0, 6),
            maxWidth: max(320, constraints.maxWidth),
            maxHeight: 340,
            popupBuilder: (_, _) => TextFieldTapRegion(
              child: ListenableBuilder(
                listenable: session,
                builder: (context, _) => Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: context.spacing.space2,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PaletteFilterBar(session: session),
                      if (session.choices case final choices?)
                        Flexible(
                          child: PaletteListKeys(
                            session: session,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: context.spacing.space2,
                              ),
                              child: PaletteShortList(
                                session: session,
                                choices: choices,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            builder: (context, _) => TextFieldTapRegion(
              child: PaletteQueryBox(
                session: session,
                fill: Color.alphaBlend(
                  context.colors.contentPrimary.withValues(alpha: 0.06),
                  Surface.colorOf(context),
                ),
                child: _bar(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 40),
    child: Row(
      children: [
        SizedBox(
          width: context.spacing.space10,
          child: Icon(
            Icons.search_rounded,
            size: 18,
            color: context.colors.contentInfo,
          ),
        ),
        Expanded(
          child: PaletteQuery(
            session: session,
            look: FieldLook(hint: session.step.request.hint),
          ),
        ),
        SizedBox(
          width: context.spacing.space10,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : 120.ms,
            child: switch (session.clear) {
              null => null,
              final clear => Button.icon(
                label: "Clear",
                icon: const Icon(Icons.close_rounded),
                size: ButtonSize.small,
                onPressed: clear,
              ),
            },
          ),
        ),
      ],
    ),
  );
}
