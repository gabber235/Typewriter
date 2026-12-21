# Widgetbook

Mirror ownership under `panel/lib/` in `panel/widgetbook/lib/stories/`. Move stories
with their component. Group shared components by owner even when only one feature
uses them. Override `UseCase.path` only to clarify navigation within that ownership.

Name annotated files `.stories.dart`. Keep scenario support beside its stories and use
a component directory for multiple files.

## Story construction

Every story returns a `Story` (`lib/support/story.dart`): the real panel over a test kit world, the
same `PanelStage` widget tests pump. Screens open at their real route
(`at: PanelLocation.route(...)`); components that no route shows alone use
`PanelLocation.component(...)`. Never build a separate app, scaffold or provider override list.

State is chosen with the test kit's traits, never with provider overrides: `signedIn`, `realm`,
`membership`, `offline`, `compact`, `dark` and the rest. A knob that changes state is a trait knob,
`context.knobs.traits("Join codes", {"None": [...], "Few": [...]})`, so every edge case a widget
test can set up is a knob. Story data is seeded: build it with the test kit's `Generator` from the
`context.knobs.seed()` knob, so it looks the same on every reload. Stateful doubles keep stories
clickable: saving, creating and failing go through them.

Show states a user meets (loading, empty, failing, offline, compact), not helper demos, debug text
or instructions inside the preview. One story per component; variants are knobs unless they need a
different world. Keep knob labels unique within each use case.

`test/every_story_test.dart` renders every story with each option of each choice knob and fails
when one throws or overflows. Behaviour tests of a story pump it with
`pumpStory` from `test/support/stories.dart` and act through the test kit's drivers.

## Verification

Format changed Dart files. After changing annotated stories, `cargo xtask generate`
rebuilds `lib/main.directories.g.dart`. The `panel` check covers Widgetbook analysis
and tests. Test distinct interactive story behaviour and exhaustive catalog coverage.
