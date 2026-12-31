import "package:typewriter_panel/typewriter_panel.dart";

// ignore_for_file: prefer_initializing_formals

typedef CommandSurfaceEffectCallback = FutureOr<void> Function(
  SearchSurfaceEffect effect,
);

/// Admits command execution and publishes feedback for one search surface.
///
/// A running command rejects another submission. Completion publishes its
/// result, applies the surface effect, then executes host effects in order.
/// Host effects can therefore continue after a surface closes. Disposal stops
/// subsequent state publication; it does not cancel command work already begun.
/// Thrown command or effect errors become failed feedback while mounted, in
/// words for a person: the text of an error only goes to the log.
///
/// Host effects may read from the surface that ran the command, so a surface
/// that closes itself waits for [outcomeApplied] before it releases anything.
class CommandController with ChangeNotifier {
  CommandController({
    required CommandSurfaceEffectCallback effectCallback,
    required SearchPromptHost prompts,
    List<SearchHostEffectExecutor<SearchHostEffect>> hostEffectExecutors =
        const [],
  }) : _effectCallback = effectCallback,
       _executionContext = SearchCommandExecutionContext(prompts: prompts),
       _hostEffectExecutors = _validateHostEffectExecutors(hostEffectExecutors);

  final CommandSurfaceEffectCallback _effectCallback;
  final SearchCommandExecutionContext _executionContext;
  final List<SearchHostEffectExecutor<SearchHostEffect>> _hostEffectExecutors;

  var _disposed = false;
  var _state = const SearchCommandExecutionState.idle();

  SearchCommandExecutionState get state => _state;

  /// Completes once the last submitted command and all its effects are done.
  Future<void> get outcomeApplied => _outcomeApplied;
  Future<void> _outcomeApplied = Future.value();

  /// Whether the last command is done and its effects still run.
  bool get isApplyingOutcome => _applyingOutcome;
  var _applyingOutcome = false;
  Timer? _reset;

  SearchCommandSubmitResult execute(
    SearchCommand command,
    SearchCommandTarget target,
  ) {
    if (_state is SearchCommandRunning) {
      return SearchCommandSubmitResult.busy;
    }
    if (command.evaluate(target) is! SearchCommandEnabled) {
      return SearchCommandSubmitResult.notApplicable;
    }

    _reset?.cancel();
    _outcomeApplied = _execute(command, target);
    return SearchCommandSubmitResult.submitted;
  }

  Future<void> _execute(
    SearchCommand command,
    SearchCommandTarget target,
  ) async {
    if (_disposed) return;

    final resultIds = target.selection.map((result) => result.id).toSet();
    _state = SearchCommandExecutionState.running(
      command: command.id,
      resultIds: resultIds,
    );
    notifyListeners();

    try {
      final result = await command.execute(_executionContext, target);
      if (_disposed) return;

      switch (result) {
        case SearchCommandResultCancelled():
          _state = const SearchCommandExecutionState.idle();
          notifyListeners();
          return;
        case SearchCommandResultFailed(:final message, :final surfaceEffect):
          _state = SearchCommandExecutionState.failed(
            command: command.id,
            resultIds: resultIds,
            message: message,
          );
          notifyListeners();
          _applyingOutcome = true;
          await _effectCallback(surfaceEffect);
        case SearchCommandResultCompleted(
          :final surfaceEffect,
          :final hostEffects,
        ):
          _state = SearchCommandExecutionState.completed(
            command: command.id,
            resultIds: resultIds,
          );
          notifyListeners();
          _applyingOutcome = true;
          await _effectCallback(surfaceEffect);
          await _executeHostEffects(hostEffects);
      }
    } on Object catch (error, stackTrace) {
      debugPrint(error.toString());
      debugPrint(stackTrace.toString());
      if (_disposed) return;
      _state = SearchCommandExecutionState.failed(
        command: command.id,
        resultIds: resultIds,
        message: switch (error) {
          ToldFailure(:final message) => message,
          _ =>
            "Something went wrong. Try again. If it keeps happening, send us "
                "the support details.",
        },
        details: switch (error) {
          DetailedFailure(:final details) => details,
          _ => ["Command: ${command.id.value}", "Reason: ${error.runtimeType}"],
        },
      );
      notifyListeners();
    } finally {
      _applyingOutcome = false;
    }
    _clearLater();
  }

  Future<void> _executeHostEffects(List<SearchHostEffect> effects) async {
    for (final effect in effects) {
      final executor = _hostEffectExecutors
          .where((candidate) => candidate.accepts(effect))
          .firstOrNull;
      if (executor == null) {
        throw StateError(
          "No executor registered for host effect ${effect.runtimeType}.",
        );
      }
      await executor(effect);
    }
  }

  void _clearLater() {
    if (_disposed) return;
    _reset = Timer(_state is SearchCommandFailed ? 10.seconds : 3.seconds, () {
      _state = const SearchCommandExecutionState.idle();
      notifyListeners();
    });
  }

  @override
  void dispose() {
    assert(!_disposed);
    _disposed = true;
    _reset?.cancel();
    super.dispose();
  }
}

List<SearchHostEffectExecutor<SearchHostEffect>> _validateHostEffectExecutors(
  List<SearchHostEffectExecutor<SearchHostEffect>> executors,
) {
  final indexed = <Type>{};
  for (final executor in executors) {
    if (!indexed.add(executor.effectType)) {
      throw ArgumentError.value(
        executors,
        "executors",
        "Multiple executors registered for ${executor.effectType}.",
      );
    }
  }
  return List.unmodifiable(executors);
}
