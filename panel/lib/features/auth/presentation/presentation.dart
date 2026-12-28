/// Authentication routes and widgets.
///
/// These consumers initiate authentication but do not retain session state or
/// interpret provider claims.
library;

export "route.dart";
// The world of the stories has everyday names, such as Box and Line, which stay
// inside of it.
export "story/story.dart"
    show
        CardBuilder,
        From,
        Line,
        Question,
        StoryClock,
        StoryMoment,
        StoryStage,
        Tale,
        Task,
        storyClockProvider,
        storyPixelsProvider,
        storyTales;
