part of "../portable_presentation_renderer.dart";

final _styledText = skir.TypeTemplate.createNamed(
  definition: skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "6f56d39e860a4d819f4b8e5ea641bddf",
    ),
    revision: 1,
  ),
  arguments: const [],
);

extension _PortableComputedText on PortablePresentationNodeRenderer {
  /// Shows nothing while the payload is missing, or where no Realm can answer.
  Widget _renderComputedText(
    skir.ComputedTextElement element,
    PortablePresentationScope childScope,
  ) {
    final compute = childScope.host?.capabilities.compute;
    if (compute == null) return const SizedBox.shrink();
    return switch (childScope.evaluate(element.payload)) {
      PortableExpressionAvailable(:final value)
          when value != skir.DataValue.unfilled =>
        _ComputedText(
          capability: element.capability,
          payload: value,
          ask: () => compute(
            capabilityId: element.capability,
            payload: value,
            expectedResultType: _styledText,
          ),
        ),
      PortableExpressionFailed(:final message) => _diagnostic(message),
      _ => const SizedBox.shrink(),
    };
  }
}

/// Either the runs of a text or why there are none.
@freezed
sealed class _ComputedAnswer with _$ComputedAnswer {
  const factory _ComputedAnswer.runs(List<StyledTextRun> runs) = _ComputedRuns;

  const factory _ComputedAnswer.problem(String message) = _ComputedProblem;
}

class _ComputedText extends HookWidget {
  const _ComputedText({
    required this.capability,
    required this.payload,
    required this.ask,
  });

  /// How long typing must rest before the Realm is asked again.
  static const _pause = Duration(milliseconds: 200);

  final skir.CapabilityId capability;
  final skir.DataValue payload;
  final Future<skir.ComputationResult> Function() ask;

  @override
  Widget build(BuildContext context) {
    final answer = useState<_ComputedAnswer?>(null);
    useEffect(() {
      var current = true;
      Future<void> read() async {
        final next = await _answer();
        if (current) answer.value = next;
      }

      // The answer before stays until the next one, so typing does not flicker.
      final timer = Timer(
        answer.value == null ? Duration.zero : _pause,
        () => unawaited(read()),
      );
      return () {
        current = false;
        timer.cancel();
      };
    }, [capability, payload]);
    return switch (answer.value) {
      _ComputedRuns(:final runs) when runs.isNotEmpty => StyledTextPreview(
        runs: runs,
      ),
      _ComputedProblem(:final message) => _LiveText(message),
      _ => const SizedBox.shrink(),
    };
  }

  Future<_ComputedAnswer> _answer() async {
    final skir.ComputationResult result;
    try {
      result = await ask();
    } on Object {
      return const _ComputedAnswer.problem("The preview could not be loaded");
    }
    return switch (result) {
      skir.ComputationResult_successWrapper(:final value) =>
        switch (StyledTextRun.listFrom(value.value)) {
          final runs? => _ComputedAnswer.runs(runs),
          null => const _ComputedAnswer.problem(
            "The Realm sent a text this panel cannot read",
          ),
        },
      skir.ComputationResult_invalidErrorWrapper(:final value) ||
      skir.ComputationResult_unavailableErrorWrapper(
        :final value,
      ) => _ComputedAnswer.problem(
        value.diagnostics.map((item) => item.message).join("\n"),
      ),
      skir.ComputationResult_permissionDeniedErrorWrapper(:final value) =>
        _ComputedAnswer.problem(value.message),
      _ => const _ComputedAnswer.problem("The preview is not available now"),
    };
  }
}
