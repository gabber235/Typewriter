import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final target = TestSelectableIdentifier(id: "target");
  final other = TestSelectableIdentifier(id: "other");

  testWidgets("an item works out its menu only once somebody asks for it", (
    tester,
  ) async {
    final source = _CountingSource();
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(_Items([target, other], source: source)),
    );
    final selection = panel.container.read(selectionProvider.notifier);

    selection.selectAll([target]);
    await panel.settle();
    selection.selectAll([other]);
    await panel.settle();
    expect(source.asked, 0);

    final menu = await panel.item("target").contextMenu();
    expect(source.asked, greaterThan(0));
    await menu.choose("Record selection");
    expect(source.operation.executions, [
      [target],
    ]);

    source.asked = 0;
    selection.selectAll([other]);
    await panel.settle();
    expect(source.asked, 0);
  });

  testWidgets("selecting builds only the items it changes", (tester) async {
    final items = [
      for (var i = 0; i < 4; i++) TestSelectableIdentifier(id: "item $i"),
    ];
    final built = <String>[];
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        _Items(items, source: _CountingSource(), onBuild: built.add),
      ),
    );
    final selection = panel.container.read(selectionProvider.notifier)
      ..selectAll([items[0]]);
    await panel.settle();

    built.clear();
    selection.selectAll([items[1]]);
    await panel.settle();
    expect(built.toSet(), {"item 0", "item 1"});
  });

  testWidgets("what an item shows keeps its state when it is selected", (
    tester,
  ) async {
    var started = 0;
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        _Items(
          [target],
          source: _CountingSource(),
          child: _Starts(onStart: () => started++),
        ),
      ),
    );

    final selection = panel.container.read(selectionProvider.notifier)
      ..selectAll([target]);
    await panel.settle();
    selection.clear();
    await panel.settle();
    expect(started, 1);
  });
}

final class _CountingSource implements SelectionOperationSource {
  final operation = RecordingSelectionOperation();
  int asked = 0;

  @override
  List<SelectionOperation> operationsFor(
    WidgetRef ref,
    List<Selectable> selection,
  ) {
    asked++;
    return selection.isEmpty ? const [] : [operation];
  }

  @override
  List<SelectionOperation>? operationsForTargets(
    WidgetRef ref,
    List<SelectableIdentifier> targets,
  ) => null;
}

class _Items extends HookWidget {
  const _Items(this.items, {required this.source, this.onBuild, this.child});

  final List<TestSelectableIdentifier> items;
  final SelectionOperationSource source;
  final ValueChanged<String>? onBuild;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SelectionOperationsRoot(
    source: source,
    child: Column(
      children: [
        for (final item in items)
          HookBuilder(
            builder: (context) => Selector(
              selectableId: item,
              focusNode: useFocusNode(),
              builder: (_, _, _) {
                onBuild?.call(item.id);
                return SizedBox(
                  width: 180,
                  height: 80,
                  child: child ?? Text(item.id),
                );
              },
            ),
          ),
      ],
    ),
  );
}

class _Starts extends HookWidget {
  const _Starts({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      onStart();
      return null;
    }, const []);
    return const Text("target");
  }
}
