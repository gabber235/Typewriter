import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/shared/search.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The palette in a window of its own, over a source in each state it can
/// have, and at each step of narrowing the results with a filter.
@widgetbook.UseCase(
  name: "Search window",
  type: PaletteContent,
  path: "Search/Search window",
)
Widget paletteUseCase(BuildContext context) {
  final config = _configFromKnobs(context);
  final initialQuery = context.knobs.string(
    label: "Initial query",
    initialValue: "",
  );
  final action = context.knobs.object.dropdown(
    label: "In use",
    options: const [
      "Just opened",
      "Typing the name of a filter",
      "Choosing its value",
      "Two filters and a word",
      "A filter that leaves out",
      "Either of two filters in a group",
      "A group that is still open",
      "Filters that leave nothing",
      "Running an action",
    ],
  );

  return Story(
    const [],
    presses: [
      ...switch (action) {
        "Typing the name of a filter" => [Press.typing("ferry b")],
        "Choosing its value" => [Press.typing("map type:")],
        "Two filters and a word" => [
          Press.typing('book:"Story book" type:Dialogue map'),
        ],
        "A filter that leaves out" => [Press.typing("not type:Dialogue map")],
        "Either of two filters in a group" => [
          Press.typing('!(type:Dialogue | book:"Coastal Tales") & map'),
        ],
        "A group that is still open" => [
          Press.typing("map !(type:Dialogue | "),
        ],
        "Filters that leave nothing" => [Press.typing("page:Market ferry")],
        "Running an action" => [Press.on("Copy name")],
        _ => const [],
      },
    ],
    at: PanelLocation.component(
      _OpenPalette(
        PaletteRequest(
          contributionBuilder: (_) => SearchContribution(
            session: _sessionFromConfig(
              config,
              actionsFinish: action != "Running an action",
            ).copyWith(initialQuery: initialQuery),
          ),
          hint: "Search entries, pages, books, organizations",
          rowRenderers: mockSampleRowRenderers,
        ),
      ),
    ),
  );
}

/// When someone else renames a quest in the story of a changed order: late
/// enough to have looked at the results first.
const searchOrderChangesAfter = Duration(seconds: 4);

/// The resources of a Realm, as the global search finds them.
@widgetbook.UseCase(
  name: "Search window in a Realm",
  type: PaletteContent,
  path: "Search/Search window",
)
Widget paletteRealmUseCase(BuildContext context) {
  final generator = Generator(context.knobs.seed());
  List<Tag> tags(String kind, int count) => generator
      .list(count, (generator) => tag("${generator.title()} $kind"))
      .sortedBy((tag) => tag.name);
  final quests = tags("quest", 8);
  final places = tags("place", 4);
  final resources = context.knobs.traits("Resources", {
    "All loaded": [
      realm(tags: [...quests, ...places]),
    ],
    "More than is loaded": [
      realm(tags: [...tags("quest", 240), ...places]),
    ],
    "The rest arrives slowly": [
      realm(tags: [...tags("quest", 240), ...places]),
      latency(const Duration(milliseconds: 1500)),
    ],
    "Order changes": [
      realm(tags: [...quests, ...places]),
      remoteChange(
        (edit) => edit.set(
          authoredFieldLocation(quests.first.tagId, ["name"]),
          skir.DataValue.wrapStringValue("Zzyzx Road quest"),
        ),
        after: searchOrderChangesAfter,
      ),
    ],
  });
  return Story(
    [signedIn(ada, organization: acme), ...resources],
    presses: [
      // Far below what is loaded, where the rows still have to arrive.
      if (resources.any((trait) => trait.slot == Slot.latency))
        Press.scrolling<SearchTreeRowWidget>(6500),
    ],
    at: PanelLocation.component(
      _OpenPalette(
        PaletteRequest(
          contributionBuilder: (ref) => SearchContribution(
            session: mockSearchSession(
              RealmAuthoringSearchSource(
                    ref: ref,
                    organizationId: storyRealmScope.organizationId,
                    realmId: storyRealmScope.realmId,
                  )
                  .debounced(100.ms)
                  .inSection(id: "resources", title: (_) => "Resources"),
            ),
          ),
          hint: "Search resources",
          rowRenderers: {
            authoringResourceSearchResultType.rowRendererId:
                buildAuthoringResourceSearchResultItem,
          },
          openableSections: true,
        ),
      ),
    ),
  );
}

/// Opens [request] at once, and again from its button after it closed.
class _OpenPalette extends StatefulWidget {
  const _OpenPalette(this.request);

  final PaletteRequest<void> request;

  @override
  State<_OpenPalette> createState() => _OpenPaletteState();
}

class _OpenPaletteState extends State<_OpenPalette> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open();
    });
  }

  void _open() => unawaited(showPalette(context, widget.request));

  @override
  Widget build(BuildContext context) => Center(
    child: Button(
      label: "Search",
      strength: ButtonStrength.solid,
      onPressed: _open,
    ),
  );
}

/// What the source answers, by how the person who searches would tell it.
const _results =
    <String, (MockSearchDisplayState, {bool hasData, bool hasHint})>{
      "Found": (.ready, hasData: true, hasHint: false),
      "Found, with a hint": (.ready, hasData: true, hasHint: true),
      "Found, but a part failed": (.error, hasData: true, hasHint: false),
      "Still searching": (.loading, hasData: false, hasHint: false),
      "Nothing found": (.ready, hasData: false, hasHint: false),
      "Only a hint": (.ready, hasData: false, hasHint: true),
      "Search failed": (.error, hasData: false, hasHint: false),
    };

_SearchStoryConfig _configFromKnobs(BuildContext context) {
  final results = context.knobs.object.dropdown(
    label: "Results",
    options: _results.keys.toList(),
    labelBuilder: (value) => value,
  );
  final (state, :hasData, :hasHint) = _results[results]!;

  final searchDelay = context.knobs.duration(
    label: "Search delay",
    initialValue: 750.ms,
  );

  return _SearchStoryConfig(
    state: state,
    hasData: hasData,
    hasHint: hasHint,
    searchDelay: searchDelay,
  );
}

SearchSession<void> _sessionFromConfig(
  _SearchStoryConfig config, {
  required bool actionsFinish,
}) {
  final source = mockMixedGlobalSearchSource(
    state: config.state,
    hasData: config.hasData,
    includeGuidance: config.hasHint,
    searchDelay: config.searchDelay,
  );
  return mockSearchSession(
    source.debounced(250.ms).cached(),
    commands: mockSampleCommands(source, finish: actionsFinish),
  );
}

class _SearchStoryConfig {
  const _SearchStoryConfig({
    required this.state,
    required this.hasData,
    required this.hasHint,
    required this.searchDelay,
  });

  final MockSearchDisplayState state;
  final bool hasData;
  final bool hasHint;
  final Duration searchDelay;
}
