/// Says that whoever starts a request tells its failure, so nothing of it stays
/// behind in the unsaved work of the person.
///
/// A widget gets one from `tellingFailures`, which also tells a failure that
/// comes after the widget is gone. An action only passes it on.
final class ToldFailures {
  const ToldFailures();
}
