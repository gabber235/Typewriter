import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

enum _Comes {
  arriving("Opens the panel"),
  signedOut("Just signed out");

  const _Comes(this.label);

  final String label;
}

/// The page everyone who is signed out lands on. Stories in it tell what
/// Typewriter does, one after the other. Press Sign in to see it wait for the
/// browser, and fail when the knob says so.
@widgetbook.UseCase(
  name: "Sign in page",
  type: AuthPage,
  path: "Signing in/Account",
)
Widget authPageUseCase(BuildContext context) {
  final comes = context.knobs.object.segmented(
    label: "Somebody",
    options: _Comes.values,
    initialOption: _Comes.arriving,
    labelBuilder: (comes) => comes.label,
  );
  final fails = context.knobs.boolean(label: "Signing in fails");
  return Story([
    _SignsIn(signedOut: comes == _Comes.signedOut, fails: fails),
    _StoryIsAt(storyTales.first),
  ], at: const PanelLocation.route(AuthRoute()));
}

/// Two zombies scare a miner. It sells quests and answers that matter.
@widgetbook.UseCase(
  name: "The littlest gatekeeper",
  type: AuthPage,
  path: "Signing in/Stories on the page",
)
Widget littlestGatekeeperUseCase(BuildContext context) =>
    _tale(context, const LittlestGatekeeper());

/// Two people hook each other. It sells cutscenes and building together.
@widgetbook.UseCase(
  name: "The big one",
  type: AuthPage,
  path: "Signing in/Stories on the page",
)
Widget theBigOneUseCase(BuildContext context) =>
    _tale(context, const TheBigOne());

/// Somebody tall is afraid of water. It sells a world that is different for
/// each player.
@widgetbook.UseCase(
  name: "Ankle deep",
  type: AuthPage,
  path: "Signing in/Stories on the page",
)
Widget ankleDeepUseCase(BuildContext context) =>
    _tale(context, const AnkleDeep());

/// The night ends when everybody sleeps. It sells rules that wait for a group.
@widgetbook.UseCase(
  name: "One more block",
  type: AuthPage,
  path: "Signing in/Stories on the page",
)
Widget oneMoreBlockUseCase(BuildContext context) =>
    _tale(context, const OneMoreBlock());

/// The page with one of its stories, from any of its moments on. Press an answer
/// in the game to choose it yourself.
Widget _tale(BuildContext context, Tale tale) {
  final moment = context.knobs.object.dropdown(
    label: "The story is at",
    options: tale.moments.keys.toList(),
    initialOption: tale.moments.keys.first,
    labelBuilder: (moment) => moment,
  );
  final answers = tale.question!.answers;
  final answer = context.knobs.object.segmented(
    label: "The player answers",
    options: answers,
    initialOption: answers.first,
    labelBuilder: (answer) => answer,
  );
  return Story([
    const _SignsIn(signedOut: false, fails: false),
    _StoryIsAt(tale, moment: moment, answer: answers.indexOf(answer)),
  ], at: const PanelLocation.route(AuthRoute()));
}

/// Somebody who signs in in their browser, which takes a moment.
final class _SignsIn extends Trait {
  const _SignsIn({required this.signedOut, required this.fails});

  final bool signedOut;
  final bool fails;

  static const _browser = Duration(seconds: 3);

  @override
  Slot get slot => const Slot("signing in");

  @override
  String get description => "somebody who signs in in their browser";

  @override
  void applyTo(WorldBuilder world) {
    if (signedOut) {
      world.overrides.add(signedOutHereProvider.overrideWith(_JustLeft.new));
    }
    world.onStart((world) {
      world.session.onSignIn = () async {
        await Future<void>.delayed(_browser);
        if (fails) throw StateError("The browser window was closed");
      };
    });
  }
}

final class _JustLeft extends SignedOutHere {
  @override
  bool build() => true;
}

/// A story goes on from one of its moments, so nobody has to wait for it. After
/// it come the others, as on the real page.
final class _StoryIsAt extends Trait {
  const _StoryIsAt(this.tale, {this.moment, this.answer = 0});

  final Tale tale;

  /// The name of one of its moments, or none for its beginning.
  final String? moment;

  /// Which of the answers was given, once there is one.
  final int answer;

  @override
  Slot get slot => const Slot("story of the sign in page");

  @override
  String get description => "${tale.name} is at: ${moment ?? "the beginning"}";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    storyClockProvider.overrideWith((ref) {
      final clock = StoryClock(
        tale: tale,
        at: tale.moments[moment] ?? 0,
        chosen: answer,
      );
      ref.onDispose(clock.dispose);
      return clock;
    }),
  );
}
