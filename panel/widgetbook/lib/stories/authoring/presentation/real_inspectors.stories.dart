import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

const _oil = ExampleKind("Minecraft item", {
  "type": "minecraft:potion",
  "amount": 3,
  "components": ExampleKind("On top of its type", {
    "overrides": [
      ExampleKind("Custom name", {"text": "<gold>Keeper's lantern oil"}),
      ExampleKind("Lore", {
        "lines": [
          "<gray>Burns all night.",
          "<gray>Smells of <aqua>whale</aqua>.",
        ],
      }),
      ExampleKind("Enchantments", {
        "levels": {"minecraft:unbreaking": 3, "minecraft:mending": 1},
      }),
      ExampleKind("Dyed color", {"color": 0xffd9822b}),
      ExampleKind("Food", {
        "nutrition": 4,
        "saturation": 2.5,
        "canAlwaysEat": true,
      }),
      ExampleKind("Potion contents", {
        "potion": "minecraft:night_vision",
        "color": 0xff1e88e5,
        "effects": [
          {
            "effect": "minecraft:glowing",
            "amplifier": 1,
            "duration": Duration(seconds: 90),
          },
        ],
      }),
    ],
    "removed": <Object?>[],
  }),
});

const _items = [
  ExampleResource("Give Item Action", "give_oil", fields: {"item": _oil}),
  ExampleResource(
    "Drop Item Action",
    "wreckage",
    fields: {
      "item": _oil,
      "at": {"world": "minecraft:overworld", "x": 12, "y": 63, "z": 40},
    },
  ),
  ExampleResource(
    "Remove Item Action",
    "pay_the_toll",
    fields: {"amount": 2, "matches": ExampleFormula("item.stack.amount > 0")},
  ),
];

const _kinds = [
  ExampleResource(
    "Give Item Action",
    "sturdy_wings",
    fields: {
      "item": ExampleKind("Minecraft item", {
        "type": "minecraft:elytra",
        "amount": 1,
        "components": ExampleKind("On top of its type", {
          "overrides": [
            ExampleKind("Unbreakable"),
            ExampleKind("Repair cost", {"levels": 3}),
          ],
          "removed": <Object?>[],
        }),
      }),
    },
  ),
  ExampleResource("Remove Item From Slot Action", "hat_off"),
  ExampleResource("Variable Event", "coins_changed"),
];

const _timesAndNumbers = [
  ExampleResource(
    "Calendar Event",
    "low_tide",
    fields: {
      "schedule": ExampleKind("Cron", {
        "expression": "0 6 * * 1-5",
        "zone": {"id": "Europe/Amsterdam"},
      }),
    },
  ),
  ExampleResource(
    "Burn Player Action",
    "too_close_to_the_lamp",
    fields: {"duration": Duration(seconds: 4)},
  ),
  ExampleResource(
    "Add Potion Effect Action",
    "see_in_the_dark",
    fields: {
      "effect": {
        "type": "minecraft:night_vision",
        "duration": Duration(minutes: 8),
        "level": 2,
      },
    },
  ),
];

const _places = [
  ExampleResource(
    "Teleport Action",
    "to_the_lamp_room",
    fields: {
      "to": ExampleKind("Position", {
        "world": "minecraft:overworld",
        "x": 128.5,
        "y": 92,
        "z": -340.25,
        "yaw": 90,
        "pitch": -12,
      }),
    },
  ),
  ExampleResource("Trigger Audience", "in_the_harbour"),
];

const _texts = [
  ExampleResource(
    "Rich Message Action",
    "keeper_shouts",
    fields: {
      "message":
          "<gold><bold>Keeper</bold></gold> <gray>»</gray> Mind the "
          "<aqua>third step</aqua>!",
    },
  ),
  ExampleResource(
    "Switch Server Action",
    "sail_away",
    fields: {"server": "islands"},
  ),
];

/// One resource of every type of the town, and of the types it has none of.
@widgetbook.UseCase(
  name: "Every type",
  type: InspectorScaffold,
  path: "Inspector/Whole inspector",
)
Widget everyTypeUseCase(BuildContext context) {
  const adding = [..._texts, ..._timesAndNumbers, ..._places, ..._items];
  final types = <String, String>{
    for (final (name, _) in ExampleRealm.named.reversed)
      name.split(": ").first: name,
    for (final it in adding) it.type: "${it.type}: ${it.name}",
  };
  return _inspecting(
    context,
    adding: adding,
    // Pages show their inspector next to what they hold.
    options: {
      for (final type in types.keys.toList()..sort()) type: types[type]!,
    },
    initial: "Book",
  );
}

@widgetbook.UseCase(
  name: "Text",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget textFieldsUseCase(BuildContext context) => _inspecting(
  context,
  adding: _texts,
  traits: const [formatsText],
  options: {
    "A formatted message": "Rich Message Action: keeper_shouts",
    "A short text": "Switch Server Action: sail_away",
    "A message with a value in it": "Simple Message Action: welcome",
  },
);

@widgetbook.UseCase(
  name: "Numbers, durations and dates",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget numbersAndTimesUseCase(BuildContext context) => _inspecting(
  context,
  adding: _timesAndNumbers,
  options: {
    "A schedule": "Calendar Event: low_tide",
    "A duration": "Burn Player Action: too_close_to_the_lamp",
    "An effect with a level": "Add Potion Effect Action: see_in_the_dark",
    "Chances": "Random Gate: weather",
  },
);

@widgetbook.UseCase(
  name: "Places",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget placesUseCase(BuildContext context) => _inspecting(
  context,
  adding: _places,
  traits: context.knobs.traits("Players", {
    "Two online": [
      playersOnline(["Mira", "Jonas"]),
    ],
    "Nobody online": const [],
  }),
  options: {
    "Where a player goes": "Teleport Action: to_the_lamp_room",
    "Who is somewhere": "Trigger Audience: in_the_harbour",
  },
);

@widgetbook.UseCase(
  name: "Items",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget itemsUseCase(BuildContext context) => _inspecting(
  context,
  adding: _items,
  options: {
    "An item with a lot on it": "Give Item Action: give_oil",
    "An item at a place": "Drop Item Action: wreckage",
    "Which items count": "Remove Item Action: pay_the_toll",
  },
);

@widgetbook.UseCase(
  name: "Links, tags and lists",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget linksAndListsUseCase(BuildContext context) => _inspecting(
  context,
  options: {
    "Tags of a book": "Book: The drowned lighthouse",
    "What happens next": "Simple Message Action: ask_about_the_light",
    "One of several": "Random Gate: weather",
    "What changes": "Simple Action: pay_reward",
  },
);

/// Values that are one of several kinds. Some kinds hold nothing else, such as
/// a book that runs once.
@widgetbook.UseCase(
  name: "One of several kinds",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget oneOfSeveralKindsUseCase(BuildContext context) => _inspecting(
  context,
  adding: _kinds,
  options: {
    "A book that is reused": "Book: Toll gate",
    "A book that runs once": "Book: Market days",
    "A long list, on an item": "Give Item Action: sturdy_wings",
    "Which slot of a player": "Remove Item From Slot Action: hat_off",
    "What starts an event": "Variable Event: coins_changed",
  },
);

/// Fields whose type follows from something else, such as the variable an event
/// is about or the book that is used: once that is known, before it is, while
/// the Realm looks, and where it cannot tell.
@widgetbook.UseCase(
  name: "Types that follow from something else",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget typesThatFollowUseCase(BuildContext context) => _inspecting(
  context,
  options: {
    "An event about a number": "Variable Event: visits_changed",
    "A book and its uses": "Book: Toll gate",
    "A use with a value of its own": "Use Book: north_gate",
    "A use that leaves it to the book": "Use Book: south_gate",
  },
  traits: context.knobs.traits("The Realm", {
    "Knows the types": const [],
    "Waits for a variable": [
      contentTypes(
        (request) async => _meaning(
          request,
          skir.ContentTypeMeaning.wrapWaitsFor(
            authoredFieldLocation(
              _named(ExampleRealm.document, "Variable Event: visits_changed"),
              ["variable"],
            ),
          ),
        ),
      ),
    ],
    "Is still looking": [_stillLooking],
    "Cannot tell": [
      contentTypes(
        (request) async => _meaning(
          request,
          skir.ContentTypeMeaning.createUnavailable(
            code: "gone",
            message: "This follows from Visits, which has a problem.",
            at: request.resources.first,
          ),
        ),
      ),
    ],
    "Now says text": [contentTypes((request) async => _meaningText(request))],
  }),
);

/// The uses of a book while the Realm looks up what each of them asks for. A
/// shape stands where the field comes, since nothing of its type is known yet.
///
/// It has a story of its own because the test that renders every story turns one
/// knob at a time, and two lead here in "Types that follow from something else".
@widgetbook.UseCase(
  name: "A type that is still looked up",
  type: InspectorScaffold,
  path: "Inspector/Fields",
)
Widget typeStillLookedUpUseCase(BuildContext context) => _inspecting(
  context,
  options: const {"A book and its uses": "Book: Toll gate"},
  traits: [_stillLooking],
);

/// The Realm never says what a type means.
final _stillLooking = contentTypes(
  (_) => Completer<skir.ResolveContentTypesResponse>().future,
);

/// The Realm's answer in which every type means [meaning].
skir.ResolveContentTypesResponse _meaning(
  skir.ResolveContentTypesRequest request,
  skir.ContentTypeMeaning meaning,
) => contentTypesAre({
  for (final id in ExampleRealm.answers.contentTypes(request.resources).keys)
    id: meaning,
});

/// The Realm's answer in which every whole number is a text, as after someone
/// changed the type of the variable or of what a use fills in.
skir.ResolveContentTypesResponse _meaningText(
  skir.ResolveContentTypesRequest request,
) => contentTypesAre(
  ExampleRealm.answers.contentTypesWith(
    request.resources,
    ExampleRealm.document
        .resource(_named(ExampleRealm.document, "Definition: gate_price"))!
        .configuration
        .arguments
        .single
        .type,
    skir.TypeUse.wrapScalar(skir.ScalarKind.text),
  ),
);

/// Elements the Realm found problems in: each stands at its field, and the
/// header counts them.
@widgetbook.UseCase(
  name: "Problems",
  type: InspectorScaffold,
  path: "Inspector/Problems and conflicts",
)
Widget unfinishedValuesUseCase(BuildContext context) => _inspecting(
  context,
  content: ExampleRealm.troubled,
  options: {
    "A formula that is half written": "Simple Action: pays_the_toll",
    "A name nobody made": "Simple Message Action: reads_the_sign",
    "Another message": "Simple Message Action: lights_a_fire",
    "An event": "Event: asks_the_way",
  },
);

/// Values nobody filled in yet.
@widgetbook.UseCase(
  name: "Nothing filled in",
  type: InspectorScaffold,
  path: "Inspector/Whole inspector",
)
Widget nothingFilledInUseCase(BuildContext context) => _inspecting(
  context,
  adding: const [
    ExampleResource("Teleport Action", "nowhere_yet"),
    ExampleResource("Switch Server Action", "which_server"),
  ],
  options: {
    "Where a player goes": "Teleport Action: nowhere_yet",
    "Which server": "Switch Server Action: which_server",
  },
);

/// Someone else changes the message at the same moment: the notice above the
/// fields shows both, with the choice which one to keep.
@widgetbook.UseCase(
  name: "Changed by someone else",
  type: InspectorScaffold,
  path: "Inspector/Problems and conflicts",
)
Widget changedBySomeoneElseUseCase(BuildContext context) {
  const message = "Simple Message Action: ask_about_the_light";
  final resource = _named(ExampleRealm.document, message);
  return _inspecting(
    context,
    options: {message: message},
    traits: [
      bothChange(
        resource,
        mine: (edit) => edit.set(
          authoredFieldLocation(resource, ["message", "value"]),
          skir.DataValue.wrapStringValue(
            "Ask the keeper who put the light out.",
          ),
        ),
        theirs: (edit) => edit.set(
          authoredFieldLocation(resource, ["message", "value"]),
          skir.DataValue.wrapStringValue("Ask the keeper about the dark lamp."),
        ),
      ),
    ],
  );
}

/// Two people change the page itself at the same moment: the notice stands
/// above the canvas of the page too, with the room the page gives around it.
@widgetbook.UseCase(
  name: "Page changed by someone else",
  type: ResourceSurface,
  path: "Inspector/Problems and conflicts",
)
Widget pageChangedBySomeoneElseUseCase(BuildContext context) {
  const page = "Sequence: The keeper's request";
  final resource = _named(ExampleRealm.document, page);
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(),
      selected([AuthoringResourceIdentifier.inScope(showcaseScope, resource)]),
      bothChange(
        resource,
        mine: (edit) => edit.set(
          authoredFieldLocation(resource, ["name"]),
          skir.DataValue.wrapStringValue("The keeper asks"),
        ),
        theirs: (edit) => edit.set(
          authoredFieldLocation(resource, ["name"]),
          skir.DataValue.wrapStringValue("A favour for the keeper"),
        ),
      ),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        SurfaceTarget.resource(routed: resource),
      ),
    ),
  );
}

/// Several resources at once: what differs says so, and a change goes to all
/// of them.
@widgetbook.UseCase(
  name: "Several selected",
  type: InspectorScaffold,
  path: "Inspector/Whole inspector",
)
Widget severalSelectedUseCase(BuildContext context) {
  const messages = [
    "Simple Message Action: calm_sea",
    "Simple Message Action: storm_warning",
    "Simple Message Action: welcome",
  ];
  const tags = ["Tag: Harbour", "Tag: Quest", "Tag: World"];
  final selected = context.knobs.object.dropdown(
    label: "Selected",
    options: const {
      "Three tags": tags,
      "Three tags, choosing one color for all": tags,
      "Three messages": messages,
      "Three messages, choosing one value for all": messages,
      "A book and a tag": ["Book: Market days", "Tag: Quest"],
    }.entries.toList(),
    labelBuilder: (option) => option.key,
  );
  return _inspecting(
    context,
    options: const {},
    several: selected.value,
    presses: [
      if (selected.key.endsWith("for all")) Press.on("3 different values"),
    ],
  );
}

/// What is selected has not arrived yet, so its shape stands in for it.
@widgetbook.UseCase(
  name: "On its way",
  type: InspectorScaffold,
  path: "Inspector/Whole inspector",
)
Widget onItsWayUseCase(BuildContext context) => _inspecting(
  context,
  options: const {"A message": "Simple Message Action: ask_about_the_light"},
  traits: const [realmDocumentLoads],
);

/// Choosing what a link goes to, from the inspector it stands in: what fits by
/// its name, or why nothing does.
@widgetbook.UseCase(
  name: "Choosing what to link",
  type: InspectorScaffold,
  path: "Search/Pickers",
)
Widget choosingALinkUseCase(BuildContext context) {
  final opens = context.knobs.object.dropdown(
    label: "Opens",
    options: _links.keys.toList(),
  );
  final link = _links[opens]!;
  return _inspecting(
    context,
    options: {opens: link.on},
    document: link.document(),
    // A narrow window keeps the fields in a sheet that a person pulls up first.
    presses: StoryWindow.of(context) != StoryWindow.desktop
        ? const []
        : context.knobs.startsOpen([
            for (final opener in link.openers) Press.on(opener),
          ]),
  );
}

final _links =
    <
      String,
      ({String on, List<String> openers, AuthoringDocument Function() document})
    >{
      "The parents of a tag": (
        on: "Tag: Quest",
        openers: ["Add item", "Choose what to link"],
        document: () => ExampleRealm.document,
      ),
      "The page of an element": (
        on: "Simple Message Action: welcome",
        openers: ["Link something else"],
        document: () => ExampleRealm.document,
      ),
      "The page of an element, with two of one name": (
        on: "Simple Message Action: welcome",
        openers: ["Link something else"],
        document: _twoPagesOfOneName,
      ),
      "A link with nothing to choose": (
        on: "Definition: Book import",
        openers: ["Choose what to link"],
        document: () => ExampleRealm.values.document,
      ),
    };

AuthoringDocument _twoPagesOfOneName() {
  final document = ExampleRealm.document;
  final page = _named(document, "Sequence: The keeper's request");
  final edit = AuthoringEdit.fromDocument(document)
    ..set(
      authoredFieldLocation(page, ["name"]),
      skir.DataValue.wrapStringValue("Arrival at the quay"),
    );
  return edit.toDocument();
}

skir.ResourceId _named(AuthoringDocument document, String name) =>
    ExampleContent.namesIn(document).firstWhere((it) => it.$1 == name).$2;

/// The whole panel with one of the [options] open, or [several] at once, the
/// way a click on it shows it.
Widget _inspecting(
  BuildContext context, {
  required Map<String, String> options,
  List<ExampleResource> adding = const [],
  List<String> several = const [],
  List<Trait> traits = const [],
  List<Press> presses = const [],
  String? initial,
  ExampleContent? content,
  AuthoringDocument? document,
}) {
  document ??= content?.document ?? exampleRealmWith(adding);
  final names = [
    ...several,
    if (several.isEmpty)
      if (options.length == 1)
        options.values.single
      else
        options[context.knobs.object.dropdown(
          label: "Opens",
          options: options.keys.toList(),
          initialOption: initial ?? options.keys.first,
        )]!,
  ];
  final resources = [for (final name in names) _named(document, name)];
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document, review: content?.review),
      selected([
        for (final resource in resources)
          AuthoringResourceIdentifier.inScope(showcaseScope, resource),
      ]),
      ...traits,
    ],
    presses: presses,
    // What has a page of its own shows its inspector where it is listed.
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, switch (document.open(
        resources.first,
      )) {
        final target when target.selected != null => target,
        _ => document.open(
          document.relations.parents[resources.first]?.singleOrNull ??
              resources.first,
        ),
      }),
    ),
  );
}
