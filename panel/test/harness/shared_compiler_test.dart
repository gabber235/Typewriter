import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/architecture.dart";

void main() {
  late Directory machine;

  setUp(() {
    machine = Directory.systemTemp.createTempSync("shared_compiler_test.");
    addTearDown(() => machine.deleteSync(recursive: true));
  });

  test("a new worktree starts from the app of another one", () async {
    final first = _Worktree(machine, "first");
    final second = _Worktree(machine, "second");
    expect(await first.compileAndRun(), "hello world");

    final shared = machine
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((file) => file.path.contains("panel-compiled"));
    final text = latin1.decode(shared.readAsBytesSync());
    // The compiler drops an app whose packages lie elsewhere than its own.
    expect(text, contains("org-dartlang-app:///lib/hello.dart"));
    expect(text, isNot(contains("first/panel/lib")));

    expect(await second.compileAndRun(), "hello world");
  });

  test("the sources of the worktree win from the shared app", () async {
    final first = _Worktree(machine, "first");
    final second = _Worktree(machine, "second");
    await first.compileAndRun();

    second.write("lib/name.dart", 'const name = "moon";');
    expect(await second.compileAndRun(), "hello moon");
    // Its own app is the start of the next run, and the other worktree still
    // has the old source.
    second.write("lib/name.dart", 'const name = "mars";');
    expect(await second.compileAndRun(), "hello mars");
    expect(await first.compileAndRun(), "hello world");
  });

  test("a damaged shared app costs time and nothing else", () async {
    await _Worktree(machine, "first").compileAndRun();
    for (final file in machine.listSync(recursive: true).whereType<File>()) {
      if (file.path.contains("panel-compiled")) file.writeAsStringSync("half");
    }
    expect(await _Worktree(machine, "second").compileAndRun(), "hello world");
  });
}

/// A worktree with a panel of two small libraries, on a [machine] of its own.
final class _Worktree {
  _Worktree(this.machine, String name)
    : panel = Directory("${machine.path}/$name/panel") {
    write(
      "tool/shared_compiler.dart",
      File("tool/shared_compiler.dart").readAsStringSync(),
    );
    write(
      ".dart_tool/package_config.json",
      jsonEncode({
        "configVersion": 2,
        "packages": [
          {
            "name": "typewriter_panel",
            "rootUri": "../",
            "packageUri": "lib/",
            "languageVersion": "3.10",
          },
        ],
      }),
    );
    write(
      "lib/hello.dart",
      r'import "name.dart"; String hello() => "hello $name";',
    );
    write("lib/name.dart", 'const name = "world";');
    write(
      "test/main.dart",
      'import "package:typewriter_panel/hello.dart"; '
          "void main() => print(hello());",
    );
  }

  final Directory machine;
  final Directory panel;

  void write(String path, String content) => File("${panel.path}/$path")
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(content);

  /// What the program of this worktree prints, compiled the way `flutter test`
  /// asks for it.
  Future<String> compileAndRun() async {
    final sdk = Directory(dartSdkPath());
    final cache = sdk.parent.path;
    final dart = "${sdk.path}/bin/dart";
    final app = "${panel.path}/app.dill";
    final compiler = await Process.start(
      dart,
      [
        "${panel.path}/tool/shared_compiler.dart",
        "--sdk-root",
        "$cache/artifacts/engine/common/flutter_patched_sdk/",
        "--incremental",
        "--target=flutter",
        "--output-dill",
        app,
        "--packages",
        "${panel.path}/.dart_tool/package_config.json",
        "--track-creation-locations",
        "--initialize-from-dill",
        "${panel.path}/build/cache.dill",
      ],
      environment: {"XDG_CACHE_HOME": "${machine.path}/cache"},
    );
    compiler.stdin
      ..writeln("compile ${panel.uri}test/main.dart")
      ..writeln("quit");
    final output = compiler.stdout.transform(utf8.decoder).join();
    final errors = compiler.stderr.transform(utf8.decoder).join();
    expect(
      await compiler.exitCode,
      0,
      reason: "${await output}${await errors}",
    );
    final run = await Process.run(dart, [app]);
    expect(run.exitCode, 0, reason: "${run.stderr}");
    return (run.stdout as String).trim();
  }
}
