import "dart:io";

/// The Dart SDK of the Flutter toolchain running the test. Under `flutter test`
/// the analyzer cannot derive it from Platform.resolvedExecutable (flutter_tester).
String dartSdkPath() {
  final path = "${Platform.environment["FLUTTER_ROOT"]}/bin/cache/dart-sdk";
  if (!Directory(path).existsSync()) {
    throw StateError("No Dart SDK at $path; run through flutter test");
  }
  return path;
}
