import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("a search follows an edit elsewhere and starts over once a resource it "
      "read changes", () {
    final tags = TagGraph();
    final two = skir.ResourceId(value: "tag:two");
    PortableInvocationContext context() => PortableInvocationContext(
      bindings: {
        for (final entry in tags.scope.bindings.entries) entry.key: entry.value,
      },
      catalogGeneration: tags.editing.document.generation,
      queries: tags.host.document.queries,
    );
    void rename(String name) => tags.editing
        .edit(
          label: "Rename",
          policy: EditorCommitPolicy.applyResource,
          apply: (edit) => edit.set(
            authoredFieldLocation(two, ["name"]),
            skir.DataValue.wrapStringValue(name),
          ),
        )
        .requireAccepted();
    final observation = PortableSearchObservation(context());
    final environment = PortableSearchEnvironment(
      catalog: tags.scope.catalog!,
      budget: tags.scope.budget,
      observation: observation,
      http: Client(),
      historyStorage: MemorySearchHistory(),
      historyNamespace: "test",
    );

    rename("Gamma");
    final followed = context();
    expect(observation.follow(followed), isTrue);
    expect(environment.context, same(followed));

    environment.evaluateWith(
      const {},
      portableCall("resource.configuration", [
        skir.ExpressionNode.wrapLiteral(two.toExpressionValue()),
      ]),
    );
    rename("Delta");
    expect(observation.follow(context()), isFalse);
    expect(environment.context, same(followed));
  });
}
