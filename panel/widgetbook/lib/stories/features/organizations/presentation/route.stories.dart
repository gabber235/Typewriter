import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/computer_pictures.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The page a person lands on after signing in.
///
/// Begin on the first day and go all the way: ask to join with any link or
/// code, let somebody say yes, and make an organization of your own. Drop a
/// picture on the page while you do, or press "Hold a file over it" to see it
/// wait for one. Everything takes as long as it does for real, and what you
/// change stays.
///
/// During the closed beta not everybody may make one. Begin with "Not open yet"
/// and press "Open it for them" for the moment that changes, or begin with
/// "Opened since last time" for somebody who was away then.
@widgetbook.UseCase(
  name: "Organizations page",
  type: IndexPage,
  path: "Organization/Organizations",
)
Widget indexPageUseCase(BuildContext context) {
  final begin = context.knobs.object.dropdown(
    label: "Begin with",
    options: _Start.values,
    labelBuilder: (start) => start.label,
  );
  final open = context.knobs.object.dropdown(
    label: "Open",
    options: _Open.values,
    labelBuilder: (open) => open.label,
  );
  return _IndexStory(
    key: ValueKey((begin, open)),
    begin: open.start ?? begin,
    open: open,
  );
}

enum _Start {
  few("A few"),
  firstDay("First day"),
  many("Many"),
  locked("Not open yet"),
  unlocked("Opened since last time"),
  loading("Loading"),
  notLoaded("Did not load"),
  failing("Nothing works");

  const _Start(this.label);

  final String label;
}

/// What the story presses first. Cards that open over the page need many
/// organizations.
enum _Open {
  nothing("Nothing"),
  creating("New organization", button: "New organization"),
  createCard(
    "New organization, over many",
    button: "New organization",
    onPhone: "New",
    start: _Start.many,
  ),
  joinCard(
    "Join with a link, over many",
    button: "Join with a link",
    onPhone: "Join",
    start: _Start.many,
  );

  const _Open(this.label, {this.button, this.onPhone, this.start});

  final String label;
  final String? button;

  /// What the button says on a phone, or null when that is the same.
  final String? onPhone;

  /// Where it can be opened, or null for wherever the story begins.
  final _Start? start;

  Press? pressIn(StoryWindow window) => switch (button) {
    final button? => Press.on(
      window == StoryWindow.phone ? onPhone ?? button : button,
    ),
    null => null,
  };
}

class _IndexStory extends HookWidget {
  const _IndexStory({required this.begin, required this.open, super.key});

  final _Start begin;
  final _Open open;

  static const _answersAfter = Duration(milliseconds: 900);

  @override
  Widget build(BuildContext context) {
    final start = useState(begin);
    final service = useMemoized(() => _serviceFor(start.value), [start.value]);
    final world = useMemoized(_Opens.new, [start.value]);
    void answer({required bool accepted}) {
      final request = service.waiting.firstOrNull;
      if (request != null) service.answer(request, accepted: accepted);
    }

    final window = StoryWindow.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProviderScope(
            child: Container(
              color: context.colors.canvas,
              padding: EdgeInsets.all(context.spacing.space3),
              child: Switchboard(
                states: [for (final start in _Start.values) start.label],
                state: start.value.index,
                onChanged: (next) => start.value = _Start.values[next],
                more: [
                  Button(
                    label: "They say yes",
                    size: ButtonSize.small,
                    onPressed: () => answer(accepted: true),
                  ),
                  Button(
                    label: "They say no",
                    size: ButtonSize.small,
                    onPressed: () => answer(accepted: false),
                  ),
                  Button(
                    label: "Hold a file over it",
                    size: ButtonSize.small,
                    onPressed: world.holdFile,
                  ),
                  if (start.value == _Start.locked)
                    Button(
                      label: "Open it for them",
                      size: ButtonSize.small,
                      onPressed: world.open,
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, place) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: place.biggest),
                child: Story(
                  key: ValueKey(start.value),
                  [
                    signedIn(ada),
                    latency(_answersAfter),
                    organizationCreation(allowed: start.value != _Start.locked),
                    ownPicturesFrom(
                      ComputerPictures(
                        takes: _answersAfter * 2,
                        fails: start.value == _Start.failing,
                      ),
                    ),
                    if (start.value == _Start.unlocked) const _Waited(),
                    world,
                    if (start.value == _Start.loading)
                      silentUserBackend
                    else
                      userService(service),
                  ],
                  at: const PanelLocation.route(IndexRoute()),
                  presses: [if (start.value == begin) ?open.pressIn(window)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static FakeUserService _serviceFor(_Start start) {
    final invites = _invites.iterator;
    skir.Organization invited(String code) => invites.moveNext()
        ? _organization(invites.current)
        : _organization("Invite $code");

    return FakeUserService(
      organizations: switch (start) {
        _Start.firstDay || _Start.loading || _Start.notLoaded => const [],
        _Start.few || _Start.failing || _Start.locked || _Start.unlocked => [
          for (final name in _names.take(3)) _organization(name),
        ],
        _Start.many => [for (final name in _names) _organization(name)],
      },
      joinRequests: switch (start) {
        _Start.few || _Start.many => [_request],
        _ => const [],
      },
      invited: invited,
      readFailure: start == _Start.notLoaded
          // The panel keeps trying after a timeout, and gives up after this.
          ? const NatsClientException(
              kind: NatsFailureKind.permission,
              message: "The story service refuses to answer",
            )
          : null,
      commandFailure: start == _Start.failing
          ? const NatsClientException(
              kind: NatsFailureKind.timeout,
              message: "The story service does not answer",
            )
          : null,
    );
  }

  static skir.Organization _organization(String name) => organizationToShow(
    organizationId: skir.recordId("organization:${name.snakeCase()}"),
    name: name,
    logoUrl: name == _withoutPicture ? "" : generateOrganizationIconUrl(name),
  );

  static skir.UserJoinRequest get _request {
    final asked = _organization("Lantern hill");
    final now = clock.now();
    return skir.UserJoinRequest(
      requestId: skir.recordId("request_to_join:lantern_hill"),
      organizationId: asked.organizationId,
      organizationName: asked.name,
      organizationLogoUrl: asked.logoUrl,
      requestedAt: now.subtract(const Duration(days: 2, hours: 3)),
      expiresAt: now.add(const Duration(days: 4, hours: 21)),
    );
  }
}

/// The person had to wait for creating the last time they were here.
final class _Waited extends Trait {
  const _Waited();

  @override
  Slot get slot => const Slot("waited for creation");

  @override
  String get description => "somebody who waited to create";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (world) => world.deviceStorage.setItem(
      CreationUnlocked.storageKey(ada.id),
      "true",
    ),
  );
}

/// Lets the story open creating, and hold a file over the panel while it runs.
final class _Opens extends Trait {
  World? _world;

  static const _holds = Duration(seconds: 4);

  void holdFile() {
    final drags = _world?.container.read(fileDragsProvider.notifier)
      ?..tell(const FilesOver());
    Timer(_holds, () => drags?.tell(const FilesGone()));
  }

  void open() =>
      _world?.container.read(creationAccessProvider.notifier).allow();

  @override
  Slot get slot => const Slot("opening creation");

  @override
  String get description => "creating can open";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => _world = started);
}

const _withoutPicture = "Copper bay";

/// Forty of them, one with a name too long for its card and one that never
/// chose a picture.
final _names = [
  "Riverside",
  "The Very Long Named Interactive Storytelling Guild of the North",
  _withoutPicture,
  for (final kind in const ["guild", "harbor", "tales", "kingdom", "workshop"])
    for (final name in const [
      "Moss",
      "Ember",
      "Frost",
      "Willow",
      "Raven",
      "Saffron",
      "Thunder",
      "Marble",
    ])
      "$name $kind",
].take(40).toList();

/// Whose invites the pasted links are, one after the other.
const _invites = ["Night market", "Paper moon", "The old mill"];
