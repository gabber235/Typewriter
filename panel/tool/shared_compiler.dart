/// The Dart compiler `flutter test` starts, with a compiled app that every
/// worktree on this machine can start from:
///
/// ```
/// flutter test --frontend-server-starter-path=<panel>/tool/shared_compiler.dart
/// ```
///
/// The compiler keeps what it compiled in one file and compiles only what
/// changed since. That file names each source by its absolute path, so in
/// another worktree none of it counts. Here the sources of the panel get a path
/// from the panel's own folder, `org-dartlang-app:///lib/main.dart`, which is
/// the same everywhere. The compiler compares the text of every source with the
/// text in the file, never its time, so a file from another branch is only
/// slower and never wrong.
library;

import "dart:async";
import "dart:convert";
import "dart:io";

const _scheme = "org-dartlang-app";

/// How many settings of the compiler keep a compiled app. One takes 200 MB.
const _kept = 6;

Future<void> main(List<String> arguments) async {
  final panel = Directory.fromUri(Platform.script.resolve("..")).absolute;
  final sdk = File(Platform.resolvedExecutable).parent;
  final own = File(_valueOf(arguments, "--initialize-from-dill")!);
  final shared = _sharedApp(arguments, sdk);
  // The worktree's own app is the closest to its sources.
  final mine = File("${own.path}.shared");
  final start = mine.existsSync() ? mine : shared;

  final compiler = await Process.start("${sdk.path}/dartaotruntime", [
    "${sdk.path}/snapshots/frontend_server_aot.dart.snapshot",
    ..._replaced(arguments, {
      "--packages": _portablePackages(
        File(_valueOf(arguments, "--packages")!),
        panel,
      ).path,
      "--initialize-from-dill": start.path,
    }),
    "--filesystem-scheme",
    _scheme,
    "--filesystem-root",
    panel.path,
  ]);
  ProcessSignal.sigterm.watch().listen(compiler.kill);
  ProcessSignal.sigint.watch().listen(compiler.kill);

  unawaited(stdin.pipe(compiler.stdin).catchError((_) {}));
  final errors = stderr.addStream(compiler.stderr);

  var saved = false;
  String? boundary;
  await for (final line
      in compiler.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    if (boundary == null && line.startsWith("result ")) {
      boundary = line.substring("result ".length);
    } else if (boundary != null && line.startsWith("$boundary ")) {
      final result = line.substring(boundary.length + 1);
      final split = result.lastIndexOf(" ");
      if (!saved && result.substring(split + 1) == "0") {
        saved = true;
        _save(File(result.substring(0, split)), mine);
        _save(mine, shared);
        _forgetOldest(shared.parent);
      }
      boundary = null;
    }
    stdout.writeln(line);
  }
  await errors;
  await stdout.flush();
  exit(await compiler.exitCode);
}

/// The value that follows [option] in [arguments].
String? _valueOf(List<String> arguments, String option) {
  final at = arguments.indexOf(option);
  return at < 0 ? null : arguments[at + 1];
}

/// [arguments] with the value of each option in [values] replaced.
List<String> _replaced(List<String> arguments, Map<String, String> values) => [
  for (final (index, argument) in arguments.indexed)
    (index == 0 ? null : values[arguments[index - 1]]) ?? argument,
];

/// A copy of the package config [source] in which the packages below [panel]
/// have a path from there.
File _portablePackages(File source, Directory panel) {
  final config = jsonDecode(source.readAsStringSync()) as Map<String, Object?>;
  final root = panel.uri.toString();
  for (final package in (config["packages"]! as List).cast<Map>()) {
    final uri = "${source.absolute.uri.resolve(package["rootUri"] as String)}";
    package["rootUri"] = "$uri/".startsWith(root)
        ? "$_scheme:///${uri.length < root.length ? "" : uri.substring(root.length)}"
        : uri;
  }
  final portable = File("${source.parent.path}/portable_package_config.json");
  _write(portable, (file) => file.writeAsStringSync(jsonEncode(config)));
  return portable;
}

/// The app all worktrees share for this compiler and these settings.
File _sharedApp(List<String> arguments, Directory sdk) {
  final settings = _replaced(arguments, {
    for (final path in const [
      "--packages",
      "--initialize-from-dill",
      "--output-dill",
    ])
      path: "",
  });
  final package = File(_valueOf(arguments, "--packages")!)
      .absolute
      .parent
      .parent
      .uri
      .pathSegments
      .lastWhere((it) => it.isNotEmpty);
  final key = jsonEncode([sdk.path, Platform.version, settings, package]);
  final cache =
      Platform.environment["XDG_CACHE_HOME"] ??
      "${Platform.environment["HOME"]}/.cache";
  return File("$cache/typewriter/panel-compiled/${_digest(key)}.dill");
}

/// A name for [text]. Two texts with one name cost time and nothing else, since
/// the compiler compares what it finds in the file.
String _digest(String text) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(text)) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return BigInt.from(hash).toUnsigned(64).toRadixString(16).padLeft(16, "0");
}

void _save(File source, File target) =>
    _write(target, (file) => source.copySync(file.path));

/// Lets [write] fill [target], which appears whole or not at all.
void _write(File target, void Function(File file) write) {
  target.parent.createSync(recursive: true);
  final partial = File("${target.path}.$pid");
  write(partial);
  partial.renameSync(target.path);
}

void _forgetOldest(Directory folder) {
  final apps = folder.listSync().whereType<File>().toList()
    ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
  for (final app in apps.skip(_kept)) {
    app.deleteSync();
  }
}
