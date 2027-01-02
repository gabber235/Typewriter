# Widgetbook

A story is the real panel over a test kit world. Never build a separate app, scaffold or list of provider
overrides.

- Set state with the test kit's traits. A knob that changes state is a trait knob (`context.knobs.traits`).
- Build data with the `Generator` from `context.knobs.seed()`, so it is the same on every reload.
- Before adding a story, look for one that can show it too. A part that every real page shows needs no
  story of its own.
- Show states people compare side by side with `StoryGroups`. Make the others knobs, named after what they
  show.
- Offer a knob only while it changes something. The test that renders every story turns one knob at a time,
  and then each knob that only this one brings.
- Name a story in words a user of the panel knows, and set `path` to one of the `catalogFolders`.
  The tree shows that name, not the class of the widget.
- Show what a user meets, such as loading, empty, failing and offline. Leave out debug text and
  instructions.
- When a story tells something by moving for longer than a moment, give it a `Film` with a mark at each
  beat. Then a person can stop at any frame, and going back shows exactly what playing showed. Record what
  a person does in it with `Film.act`.
