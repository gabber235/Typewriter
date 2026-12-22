# Widgetbook

A story is the real panel over a test kit world, the same one widget tests pump. Never build a separate
app, scaffold or list of provider overrides.

- `stories/` mirrors `panel/lib/`. Move a story with its component. Name the file `.stories.dart`.
- Return a `Story`. Open a screen at its route with `at: PanelLocation.route(...)`, and a component no
  route shows alone with `PanelLocation.component(...)`.
- Set state with the test kit's traits (`signedIn`, `offline`, `compact`, `dark`, ...). A knob that changes
  state is a trait knob: `context.knobs.traits("Join codes", {"None": [...], "Few": [...]})`.
- Build data with the seeded `Generator` from `context.knobs.seed()`, so it is the same on every reload.
  Story data lives in `lib/data/`, not in the test kit.
- Keep one story per component. Variants are knobs, with unique labels.
- Show what a user meets, such as loading, empty, failing, offline and compact. Leave out debug text and
  instructions.

Run `cargo xtask generate` after changing an annotated story. `test/every_story_test.dart` renders every
story with every knob option and fails on an error or overflow. Test a story's behaviour with `pumpStory`.
