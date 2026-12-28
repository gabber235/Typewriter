import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

skir.ResourceId _entry(String name) =>
    ExampleRealm.named.firstWhere((it) => it.$1.endsWith(": $name")).$2;

void main() {
  final document = ExampleRealm.document;
  LinkOutletField outlet(String entry, String name) =>
      document.linkOutletsOf(_entry(entry)).firstWhere((it) => it.name == name);
  Set<skir.ResourceId> after(AuthoringDocument document, String entry) => {
    for (final link in document.links)
      if (link.first == _entry(entry)) link.second,
  };

  test("an entry leads on through its triggers, and the page that holds it is "
      "not one of its outlets", () {
    expect(
      document.linkOutletsOf(_entry("calm_sea")).map((it) => it.name),
      unorderedEquals(["triggers", "refused"]),
    );
  });

  test("a line drawn from an entry adds what it leads to", () {
    final changed = document.changedRemotely(
      (edit) => edit.linkThrough(
        _entry("ask_about_the_light"),
        outlet("ask_about_the_light", "triggers"),
        _entry("calm_sea"),
      ),
    );

    expect(after(changed, "ask_about_the_light"), contains(_entry("calm_sea")));
  });

  test("a line drawn from a gate that weighs its ways adds a way", () {
    final changed = document.changedRemotely(
      (edit) => edit.linkThrough(
        _entry("weather"),
        outlet("weather", "links"),
        _entry("ask_about_the_light"),
      ),
    );

    final ways = changed
        .resource(_entry("weather"))!
        .readAt(editorRootPath.field("links"));
    expect(
      (ways as PortablePathValue<skir.DataValue>).value.authoredItems!.map(
        (way) => way.value.authoredField("weight")?.authoredInteger?.toInt(),
      ),
      [3, 1, 1],
    );
    expect(after(changed, "weather"), contains(_entry("ask_about_the_light")));
  });

  test("a line can lead to every entry that is not linked yet, but not to "
      "itself", () {
    final targets = document.outletTargets(
      _entry("calm_sea"),
      outlet("calm_sea", "triggers"),
      [
        for (final name in ["calm_sea", "welcome", "ask_about_the_light"])
          _entry(name),
      ],
    );

    expect(targets, {_entry("welcome")});
  });
}
