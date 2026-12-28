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

enum _Tells {
  beginning("The beginning", null),
  boo("Boo", StoryMoments.boo),
  answers("The answers", StoryMoments.answers),
  escape("The escape", StoryMoments.escape),
  quest("Quest done", StoryMoments.quest),
  gate("The gate", StoryMoments.gate),
  chicken("The chicken", StoryMoments.chicken),
  title("The title", StoryMoments.title),
  charge("The charge", StoryMoments.charge);

  const _Tells(this.label, this.moment);

  final String label;
  final StoryMoments? moment;
}

/// The page everyone who is signed out lands on. The story in it tells what
/// Typewriter does; press an answer in the game to choose it yourself. Press
/// Sign in to see it wait for the browser, and fail when the knob says so.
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
  final tells = context.knobs.object.dropdown(
    label: "The story is at",
    options: _Tells.values,
    initialOption: _Tells.beginning,
    labelBuilder: (tells) => tells.label,
  );
  final answer = context.knobs.object.segmented(
    label: "The player answers",
    options: storyAnswers,
    initialOption: storyAnswers.first,
    labelBuilder: (answer) => answer,
  );
  final fails = context.knobs.boolean(label: "Signing in fails");
  return Story([
    _SignsIn(signedOut: comes == _Comes.signedOut, fails: fails),
    if (tells.moment case final moment?)
      _StoryIsAt(moment, answer: storyAnswers.indexOf(answer)),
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

/// The story goes on from one of its moments, so nobody has to wait for it.
final class _StoryIsAt extends Trait {
  const _StoryIsAt(this.moment, {required this.answer});

  final StoryMoments moment;

  /// Which of the answers was given, once there is one.
  final int answer;

  @override
  Slot get slot => const Slot("story of the sign in page");

  @override
  String get description => "the story is at the ${moment.name}";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    storyClockProvider.overrideWith((ref) {
      final clock = StoryClock(at: moment.at, chosen: answer);
      ref.onDispose(clock.dispose);
      return clock;
    }),
  );
}
