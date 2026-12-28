import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The page a person lands on after signing in.
///
/// Begin on the first day and go all the way: ask to join with any link or
/// code, let somebody say yes, and make an organization of your own. Everything
/// takes as long as it does for real, and what you change stays.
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
    options: _Card.values,
    labelBuilder: (card) => card.label,
  );
  return _IndexStory(key: ValueKey((begin, open)), begin: begin, open: open);
}

enum _Start {
  few("A few"),
  firstDay("First day"),
  many("Many"),
  loading("Loading"),
  failing("Nothing works");

  const _Start(this.label);

  final String label;
}

enum _Card {
  none("Nothing", null, null),
  join("Join with a link", "Join with a link", "Join"),
  create("New organization", "New organization", "New");

  const _Card(this.label, this.button, this.buttonOnPhone);

  final String label;
  final String? button;
  final String? buttonOnPhone;
}

class _IndexStory extends HookWidget {
  const _IndexStory({required this.begin, required this.open, super.key});

  final _Start begin;
  final _Card open;

  static const _answersAfter = Duration(milliseconds: 900);

  @override
  Widget build(BuildContext context) {
    final start = useState(begin);
    final service = useMemoized(() => _serviceFor(start.value), [start.value]);
    void answer({required bool accepted}) {
      final request = service.waiting.firstOrNull;
      if (request != null) service.answer(request, accepted: accepted);
    }

    final phone = StoryWindow.of(context) == StoryWindow.phone;
    final opens = switch (start.value) {
      _Start.loading => null,
      _Start.firstDay => open.button,
      _ => phone ? open.buttonOnPhone : open.button,
    };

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
                    if (start.value == _Start.loading)
                      silentUserBackend
                    else
                      userService(service),
                  ],
                  at: const PanelLocation.route(IndexRoute()),
                  presses: [if (opens != null) Press.on(opens)],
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
        _Start.firstDay || _Start.loading => const [],
        _Start.few || _Start.failing => [
          for (final name in _names.take(3)) _organization(name),
        ],
        _Start.many => [for (final name in _names) _organization(name)],
      },
      joinRequests: switch (start) {
        _Start.few || _Start.many => [_request],
        _ => const [],
      },
      invited: invited,
      commandFailure: start == _Start.failing
          ? const NatsClientException(
              kind: NatsFailureKind.timeout,
              message: "The story service does not answer",
            )
          : null,
    );
  }

  static skir.Organization _organization(String name) => skir.Organization(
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
