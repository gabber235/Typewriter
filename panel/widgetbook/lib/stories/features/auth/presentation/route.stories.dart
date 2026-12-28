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
  conversation("Conversation", StoryPiece.conversation),
  quest("Quest", StoryPiece.quest),
  cutscene("Cutscene", StoryPiece.cutscene);

  const _Tells(this.label, this.piece);

  final String label;
  final StoryPiece? piece;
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
  final tells = context.knobs.object.segmented(
    label: "The story is at",
    options: _Tells.values,
    initialOption: _Tells.beginning,
    labelBuilder: (tells) => tells.label,
  );
  final fails = context.knobs.boolean(label: "Signing in fails");
  return Story([
    _SignsIn(signedOut: comes == _Comes.signedOut, fails: fails),
    if (tells.piece case final piece?) _StoryIsAt(piece),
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

/// The story goes on from one of its pieces, so nobody has to wait for it.
final class _StoryIsAt extends Trait {
  const _StoryIsAt(this.piece);

  final StoryPiece piece;

  @override
  Slot get slot => const Slot("story of the sign in page");

  @override
  String get description => "the story is at the ${piece.name}";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    storyClockProvider.overrideWith((ref) {
      final clock = StoryClock(at: inFullView(piece));
      ref.onDispose(clock.dispose);
      return clock;
    }),
  );
}
