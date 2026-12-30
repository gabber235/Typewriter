/// Runs panel tests and writes which lines of the panel each test file ran:
///
/// ```
/// dart --packages=$FLUTTER_ROOT/packages/flutter_tools/.dart_tool/package_config.json \
///   panel/tool/record_lines.dart --out <folder> [option of flutter test...] [test file...]
/// ```
///
/// `flutter test --coverage` adds the lines of all files up before it writes
/// them, so this asks each test process for its lines just before it stops.
/// Each file `<test file with + for />.lines` holds a row
/// `<source path>\t<line,line,...>` per source, and paths start at the root of
/// the repository. Generated sources are left out, since nobody edits them.
///
/// Options need the form `--name=value`. Without files it runs every test of
/// the panel, its test kit and its Widgetbook. It fails when a test fails, and
/// when it has no lines of a test file.
library;

import "dart:async";
import "dart:io";

import "package:flutter_tools/runner.dart" as runner;
import "package:flutter_tools/src/base/context.dart";
import "package:flutter_tools/src/base/signals.dart";
import "package:flutter_tools/src/build_system/targets/hook_runner_native.dart";
import "package:flutter_tools/src/commands/test.dart";
import "package:flutter_tools/src/context/tool_context.dart";
import "package:flutter_tools/src/context/tool_dependencies.dart";
import "package:flutter_tools/src/hook_runner.dart";
import "package:flutter_tools/src/isolated/mustache_template.dart";
import "package:flutter_tools/src/isolated/native_assets/test/native_assets.dart";
import "package:flutter_tools/src/test/runner.dart";
import "package:flutter_tools/src/test/test_device.dart";
import "package:flutter_tools/src/test/test_wrapper.dart";
import "package:flutter_tools/src/test/watcher.dart";
import "package:unified_analytics/unified_analytics.dart";
import "package:vm_service/vm_service.dart";
import "package:vm_service/vm_service_io.dart";

/// The sources whose lines count: how the test process calls them, and their
/// folder in the repository.
const _sources = {
  "package:typewriter_panel/": "panel/lib/",
  "package:typewriter_testkit/": "panel/testkit/lib/",
  "package:widgetbook_workspace/": "panel/widgetbook/lib/",
  // How the shared compiler calls the parts of a library.
  "org-dartlang-app:///": "panel/",
};

/// The packages with tests. A package inside another one comes first.
const _packages = ["panel/testkit", "panel/widgetbook", "panel"];

final _repository = Directory.fromUri(Platform.script.resolve("../.."));

Future<void> main(List<String> arguments) async {
  final outAt = arguments.indexOf("--out");
  if (outAt < 0 || outAt + 1 >= arguments.length) {
    stderr.writeln("record_lines: --out <folder> is missing");
    exit(64);
  }
  final out = Directory(arguments[outAt + 1]).absolute
    ..createSync(recursive: true);
  final rest = [...arguments]..removeRange(outAt, outAt + 2);
  final options = rest.where((it) => it.startsWith("-")).toList();
  final named = rest.where((it) => !it.startsWith("-")).map(_inRepository);

  if (Platform.environment[_inPackage] != null) {
    exit(await _record(out, options, named.toList()));
  }

  final files = named.isEmpty ? _allTests() : named.toList();
  var failed = false;
  for (final package in _packages) {
    final tests = files.where((file) => _packageOf(file) == package).toList();
    if (tests.isEmpty) continue;
    // What an earlier run left would hide that this one wrote nothing.
    for (final test in tests) {
      final lines = _linesOf(out, test);
      if (lines.existsSync()) lines.deleteSync();
    }
    final folder = "${_repository.path}$package/";
    // Flutter reads its project from the working folder and stops its process
    // after one run.
    final run = await Process.start(
      Platform.resolvedExecutable,
      [
        ...Platform.executableArguments,
        Platform.script.toFilePath(),
        "--out",
        out.path,
        ...options,
        for (final test in tests) test.substring(package.length + 1),
      ],
      workingDirectory: folder,
      environment: {_inPackage: package},
      mode: ProcessStartMode.inheritStdio,
    );
    if (await run.exitCode != 0) failed = true;
    for (final test in tests) {
      if (_linesOf(out, test).existsSync()) continue;
      stderr.writeln("record_lines: no lines of $test");
      failed = true;
    }
  }
  exit(failed ? 1 : 0);
}

const _inPackage = "TYPEWRITER_RECORD_LINES_IN";

File _linesOf(Directory out, String test) =>
    File("${out.path}/${test.replaceAll("/", "+")}.lines");

/// The path of [file] from the root of the repository.
String _inRepository(String file) {
  final path = File(file).absolute.uri.normalizePath().toFilePath();
  if (!path.startsWith(_repository.path)) {
    throw ArgumentError.value(file, "file", "is outside the repository");
  }
  return path.substring(_repository.path.length);
}

String _packageOf(String file) => _packages.firstWhere(
  (package) => file.startsWith("$package/test/"),
  orElse: () => throw ArgumentError.value(file, "file", "is no panel test"),
);

List<String> _allTests() => [
  for (final package in _packages)
    for (final file in Directory(
      "${_repository.path}$package/test",
    ).listSync(recursive: true))
      if (file is File && file.path.endsWith("_test.dart"))
        _inRepository(file.path),
]..sort();

/// Runs [tests] of the package in the working folder in this process.
Future<int> _record(Directory out, List<String> options, List<String> tests) {
  final compiler = Platform.script.resolve("shared_compiler.dart");
  return runner.run(
    [
      "test",
      "--frontend-server-starter-path=${compiler.toFilePath()}",
      ...options,
      for (final test in tests) "${_repository.path}$test",
    ],
    (dependencies) => [_command(dependencies, _LineWatcher(out, tests))],
    nativeAssetsBuilder: const TestCompilerNativeAssetsBuilderImpl(),
    overrides: <Type, Generator>{
      FlutterHookRunner: () => FlutterHookRunnerNative(),
    },
    reportCrashes: false,
    shutdownHooks: LocalSignals.instance.shutdownHooks,
    templateRenderer: const MustacheTemplateRenderer(),
  );
}

TestCommand _command(ToolDependencies dependencies, TestWatcher watcher) =>
    TestCommand(
      templateRenderer: const MustacheTemplateRenderer(),
      toolContext: dependencies.toolContext,
      nativeAssetsBuilder: dependencies.toolContext.nativeAssetsBuilder,
      testRunner: _WatchedRunner(
        watcher,
        analytics: dependencies.analytics,
        toolContext: dependencies.toolContext,
      ),
    );

/// Runs tests with a [watcher] of our own.
class _WatchedRunner implements FlutterTestRunner {
  _WatchedRunner(
    this.watcher, {
    required Analytics analytics,
    required ToolContext toolContext,
  }) : _runner = FlutterTestRunner(
         analytics: analytics,
         templateRenderer: const MustacheTemplateRenderer(),
         toolContext: toolContext,
       );

  final TestWatcher watcher;
  final FlutterTestRunner _runner;

  @override
  Future<int> runTests(
    TestWrapper testWrapper,
    List<Uri> testFiles,
    TestExecutionSpecification spec,
  ) => _runner.runTests(
    testWrapper,
    testFiles,
    TestExecutionSpecification(
      debuggingOptions: spec.debuggingOptions,
      buildInfo: spec.buildInfo,
      filter: spec.filter,
      enableVmService: true,
      watcher: watcher,
      concurrency: spec.concurrency,
      testAssetDirectory: spec.testAssetDirectory,
      flutterProject: spec.flutterProject,
      randomSeed: spec.randomSeed,
      reporter: spec.reporter,
      fileReporter: spec.fileReporter,
      timeout: spec.timeout,
      ignoreTimeouts: spec.ignoreTimeouts,
      nativeAssetsBuilder: spec.nativeAssetsBuilder,
    ),
  );

  @override
  Future<int> runTestsBySpawningLightweightEngines(
    List<Uri> testFiles,
    TestExecutionSpecification spec,
  ) => throw UnsupportedError("one process would hold the lines of all files");
}

/// Writes the lines each test process ran while it still waits to be stopped.
class _LineWatcher extends TestWatcher {
  _LineWatcher(this.out, Iterable<String> tests)
    : _tests = {
        for (final test in tests) "${_repository.uri.resolve(test)}": test,
      };

  final Directory out;

  /// The tests of this run by the name their process knows them under.
  final Map<String, String> _tests;

  @override
  Future<void> handleFinishedTest(TestDevice testDevice) async {
    final address = (await testDevice.vmServiceUri)!;
    final service = await vmServiceConnectUri(
      "${address.replace(scheme: "ws", path: "${address.path}ws")}",
    );
    try {
      String? test;
      final lines = <String, Set<int>>{};
      for (final isolate in (await service.getVM()).isolates!) {
        final libraries = (await service.getIsolate(isolate.id!)).libraries!;
        for (final library in libraries) {
          test ??= _tests[library.uri];
        }
        final report = await service.getSourceReport(
          isolate.id!,
          [SourceReportKind.kCoverage],
          reportLines: true,
          libraryFilters: _sources.keys.toList(),
        );
        for (final range in report.ranges!) {
          final source = _sourceOf(report.scripts![range.scriptIndex!].uri!);
          final hits = range.coverage?.hits;
          if (source == null || hits == null || hits.isEmpty) continue;
          (lines[source] ??= {}).addAll(hits);
        }
      }
      if (test == null) throw StateError("a test process ran no known test");
      _write(_linesOf(out, test), lines);
    } finally {
      await service.dispose();
    }
  }

  @override
  Future<void> handleTestCrashed(TestDevice testDevice) async {}

  @override
  Future<void> handleTestTimedOut(TestDevice testDevice) async {}
}

/// The path of the script [uri] in the repository, or null when it is generated
/// or not ours.
String? _sourceOf(String uri) {
  if (uri.contains("/skirout/") ||
      const [".g.dart", ".freezed.dart", ".gr.dart"].any(uri.endsWith)) {
    return null;
  }
  for (final MapEntry(key: name, value: folder) in _sources.entries) {
    if (uri.startsWith(name)) return "$folder${uri.substring(name.length)}";
  }
  return null;
}

void _write(File file, Map<String, Set<int>> lines) {
  final rows = [
    for (final MapEntry(key: source, value: ran) in lines.entries)
      "$source\t${(ran.toList()..sort()).join(",")}\n",
  ]..sort();
  file.writeAsStringSync(rows.join());
}
