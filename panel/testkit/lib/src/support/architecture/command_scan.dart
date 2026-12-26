import "dart:io";

import "package:analyzer/dart/analysis/utilities.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:typewriter_testkit/src/support/architecture/module_graph.dart";

/// The library that declares the commands, by its path below lib/.
const commandListLibrary = "shared/shortcuts/command_list.dart";

/// Where raw keys belong: the command system and the widget that draws keys.
bool mayNameKeys(String library) =>
    library.startsWith("shared/shortcuts/") ||
    library == "shared/ui/components/shortcut_display.dart";

const _keyTypes = {
  "LogicalKeyboardKey",
  "PhysicalKeyboardKey",
  "HardwareKeyboard",
  "KeyboardListener",
  "SingleActivator",
  "CharacterActivator",
  "LogicalKeySet",
  "CallbackShortcuts",
};

/// What the shortcut overview would miss or show for nothing.
///
/// Reads the syntax only, which takes seconds instead of the minute that
/// resolving the panel takes.
final class CommandScan {
  /// Scans [sources], keyed by their path below lib/.
  factory CommandScan(Map<String, String> sources) {
    final commands = _DeclaredCommands();
    _parse(sources[commandListLibrary]!).accept(commands);
    final uses = _CommandUses(commands.declared);
    final looseKeys = <String>[];
    for (final MapEntry(key: library, value: source) in sources.entries) {
      if (library == commandListLibrary) continue;
      final unit = _parse(source)..accept(uses);
      if (mayNameKeys(library)) continue;
      final keys = _KeyNames();
      unit.accept(keys);
      for (final MapEntry(key: offset, value: name) in keys.found.entries) {
        final line = unit.lineInfo.getLocation(offset).lineNumber;
        looseKeys.add("$library:$line uses $name instead of a command");
      }
    }
    return CommandScan._(
      declared: commands.declared,
      ungrouped: {
        for (final command in commands.declared)
          if (!commands.grouped.contains(command) ||
              !commands.listed.contains(command.split(".").first))
            command,
      },
      unused: {
        for (final command in commands.declared)
          if (!uses.found.contains(command) &&
              !commands.directions.contains(command) &&
              !uses.answers(commands.intents[command]))
            command,
      },
      looseKeys: looseKeys,
    );
  }

  /// Scans the panel's lib/ folder without generated files.
  factory CommandScan.panel() => CommandScan({
    for (final file in Directory("lib").listSync(recursive: true))
      if (file is File &&
          file.path.endsWith(".dart") &&
          !isGeneratedOrBarrel(file.path))
        file.path.substring("lib/".length): file.readAsStringSync(),
  });

  const CommandScan._({
    required this.declared,
    required this.ungrouped,
    required this.unused,
    required this.looseKeys,
  });

  /// Every declared command, such as `ItemCommands.delete`.
  final Set<String> declared;

  /// Commands the overview does not show.
  final Set<String> ungrouped;

  /// Commands no widget offers and whose intent nothing answers. The direction
  /// commands are never offered themselves: other commands take their keys.
  final Set<String> unused;

  /// Places that handle a key no command owns.
  final List<String> looseKeys;
}

CompilationUnit _parse(String source) => parseString(content: source).unit;

/// Collects the commands of each `...Commands` class and of its group.
final class _DeclaredCommands extends RecursiveAstVisitor<void> {
  final declared = <String>{};
  final directions = <String>{};

  /// The intent the app wide keys of a command send, by command.
  final intents = <String, String>{};
  final grouped = <String>{};

  /// The classes whose group is in `commandGroups`.
  final listed = <String>{};

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final owner = node.thisOrAncestorOfType<ClassDeclaration>();
    final value = node.initializer;
    if (owner == null) {
      if (node.name.lexeme == "commandGroups") {
        listed.addAll([
          for (final group in (value as ListLiteral).elements)
            (group as PrefixedIdentifier).prefix.name,
        ]);
      }
      return;
    }
    final className = owner.namePart.typeName.lexeme;
    // Without resolution a constructor call reads as a method call.
    if (value is! MethodInvocation) return;
    final type = value.methodName.name;
    if (type == "CommandGroup") {
      final commands = value.argumentList.arguments.last as ListLiteral;
      grouped.addAll([
        for (final command in commands.elements)
          "$className.${(command as SimpleIdentifier).name}",
      ]);
    } else if (type.endsWith("Command")) {
      final name = "$className.${node.name.lexeme}";
      declared.add(name);
      if (type == "DirectionCommand") directions.add(name);
      final sent = _IntentNames();
      value.accept(sent);
      if (sent.found case final intent?) intents[name] = intent;
    }
  }
}

/// Finds the intent inside `CommandFlutterIntent(ScrollIntent(...))`.
final class _IntentNames extends RecursiveAstVisitor<void> {
  String? found;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == "CommandFlutterIntent") {
      final intent = node.argumentList.arguments.single;
      if (intent is MethodInvocation) found = intent.methodName.name;
    }
    super.visitMethodInvocation(node);
  }
}

final class _CommandUses extends RecursiveAstVisitor<void> {
  _CommandUses(this.declared);

  final Set<String> declared;
  final found = <String>{};
  final _classes = <String>{};
  final _types = <String>{};

  /// Whether something answers [intent]. Flutter answers its own intents; an
  /// intent of the panel needs an action that names it.
  bool answers(String? intent) =>
      intent != null && (!_classes.contains(intent) || _types.contains(intent));

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    _classes.add(node.namePart.typeName.lexeme);
    super.visitClassDeclaration(node);
  }

  @override
  void visitNamedType(NamedType node) {
    _types.add(node.name.lexeme);
    super.visitNamedType(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (declared.contains(node.name)) found.add(node.name);
    super.visitPrefixedIdentifier(node);
  }
}

final class _KeyNames extends RecursiveAstVisitor<void> {
  final found = <int, String>{};

  void _check(String name, int offset) {
    if (_keyTypes.contains(name)) found[offset] = name;
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _check(node.name, node.offset);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedType(NamedType node) {
    _check(node.name.lexeme, node.offset);
    super.visitNamedType(node);
  }
}
