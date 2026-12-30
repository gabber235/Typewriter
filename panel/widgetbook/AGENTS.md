# Widgetbook

A story is the real panel over a test kit world. Never build a separate app, scaffold or list of provider
overrides.

- Set state with the test kit's traits. A knob that changes state is a trait knob (`context.knobs.traits`).
- Build data with the `Generator` from `context.knobs.seed()`, so it is the same on every reload.
- Keep one story per component and make its variants knobs.
- Name a story in words a user of the panel knows, and set `path` to one of the `catalogFolders`.
  The tree shows that name, not the class of the widget.
- Show what a user meets, such as loading, empty, failing and offline. Leave out debug text and
  instructions.
- When a story tells something by moving for longer than a moment, give it a `Film` with a mark at each
  beat. Then a person can stop at any frame, and going back shows exactly what playing showed. Record what
  a person does in it with `Film.act`.
