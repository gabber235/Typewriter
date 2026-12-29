import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/film/film.dart";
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

/// The page with one of its stories, once with each answer. Press an answer in
/// the game to choose it yourself. Where no film can play, such as in the test
/// that shows every widget, a knob goes to its moments.
Widget _tale(BuildContext context, Tale tale) {
  final answers = tale.question!.answers;
  final answer = context.knobs.object.segmented(
    label: "The player answers",
    options: answers,
    initialOption: answers.first,
    labelBuilder: (answer) => answer,
  );
  if (!Film.canPlay) {
    final moment = context.knobs.object.dropdown(
      label: "The story is at",
      options: tale.moments.keys.toList(),
      initialOption: tale.moments.keys.first,
      labelBuilder: (moment) => moment,
    );
    return Story([
      const _SignsIn(signedOut: false, fails: false),
      _StoryIsAt(
        tale,
        at: tale.moments[moment]!,
        answer: answers.indexOf(answer),
      ),
    ], at: const PanelLocation.route(AuthRoute()));
  }
  final film = Film(
    seconds: tale.ends * answers.length,
    marks: [
      for (var time = 0; time < answers.length; time++)
        for (final MapEntry(key: name, value: at) in tale.moments.entries)
          (
            name: time == 0 ? name : "$name, with the other answer",
            at: tale.ends * time + at,
          ),
    ],
    isReady: (world) =>
        world.container.read(storyPixelsProvider).hasValue &&
        world.container.read(characterFileProvider).hasValue,
    // It greets who comes, and lets go of that.
    opens: 3,
    // All of a story follows from its clock, so that is all that has to run.
    leap: (
      restart: (world) => world.container.invalidate(storyClockProvider),
      advance: (world, time) =>
          world.container.read(storyClockProvider).advance(time),
    ),
  );
  return Story(
    [
      const _SignsIn(signedOut: false, fails: false),
      _StoryIsAt(tale, answer: answers.indexOf(answer), film: film),
    ],
    at: const PanelLocation.route(AuthRoute()),
    film: film,
  );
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

/// The page begins with this story. After it come the others, as on the real
/// page, but a [film] tells the same one again.
final class _StoryIsAt extends Trait {
  const _StoryIsAt(this.tale, {this.at = 0, this.answer = 0, this.film});

  final Tale tale;

  /// How many seconds into it the page opens. A film has its own way there.
  final double at;

  /// Which of the answers is given when nobody presses one.
  final int answer;
  final Film? film;

  @override
  Slot get slot => const Slot("story of the sign in page");

  @override
  String get description => "${tale.name} is told";

  /// A film starts often, and this never changes.
  static final _kept = ProviderContainer()
    ..listen(storyPixelsProvider, (_, _) {});

  @override
  void applyTo(WorldBuilder world) {
    world.overrides.add(
      storyClockProvider.overrideWith((ref) {
        final clock = switch (film) {
          final film? => _FilmedClock(tale, chosen: answer, film: film),
          null => StoryClock(tale: tale, at: at, chosen: answer),
        };
        ref.onDispose(clock.dispose);
        return clock;
      }),
    );
    if (film == null) return;
    world.overrides.add(
      storyPixelsProvider.overrideWith(
        (ref) =>
            _kept.read(storyPixelsProvider).value ??
            _kept.read(storyPixelsProvider.future),
      ),
    );
  }
}

/// Tells one story over and over, and lets the film know what was answered.
class _FilmedClock extends StoryClock {
  _FilmedClock(Tale tale, {required super.chosen, required this.film})
    : super(tale: tale, tales: [tale]);

  final Film film;

  /// A film can be stopped, so it waits for nobody by itself.
  @override
  bool get lingers => false;

  @override
  set lingers(bool lingers) {}

  @override
  void choose(int answer) {
    if (film.acts) return super.choose(answer);
    if (!this.moment.value.asks) return;
    film.act(
      (world) => world.container.read(storyClockProvider).choose(answer),
      skips: tale.question!.until - at,
    );
  }
}
