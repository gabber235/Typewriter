/// Authentication routes and widgets.
///
/// These consumers initiate authentication but do not retain session state or
/// interpret provider claims.
library;

export "route.dart";
// The world of the story has everyday names, such as Box and Player, which stay
// inside of it.
export "story/story.dart"
    show
        Beats,
        StoryCard,
        StoryClock,
        StoryMoment,
        StoryMoments,
        StoryStage,
        storyAnswers,
        storyAt,
        storyClockProvider,
        storyPixelsProvider;
