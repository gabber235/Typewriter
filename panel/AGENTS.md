# Panel

- Import everything through `package:typewriter_panel/typewriter_panel.dart`, and Skir contracts through
  `infrastructure/protocols/skir/skir.dart` as `skir`. Export a new dependency in `lib/dependencies.dart`
  instead of importing it where you need it.
- When the module graph test fails, move the concept down to its true owner or let the upper module pass
  it in.
- Use generated Riverpod providers, Freezed models and hooks. Write one by hand only when generation cannot
  express it. Never use a typedef for a record.
- Pass loading and errors on with `mapUnready`, which keeps the current value on screen during a reload.
- Follow a Realm's document with `ref.watchDocument(scope)`, which builds again only when something you
  read of it changes. When only the outcome of a wide read counts, take it with `document.answer`. A
  widget never watches all of `workingAuthoringDocumentProvider`.
- Make everything work by keyboard alone, with visible focus. A shortcut and its button share
  one action and one enabled state.
- When a widget answers a key, offer a command from `lib/shared/shortcuts/command_list.dart` through an
  `ActionShortcut`. When none means the same, add one to its group. A widget that reads raw key events
  asks a fixed command with `read`. Never name a key in a widget, its tooltip included.
- Show every new component in a Widgetbook story.
- When a page has a heading, let the line below it tell a hidden action, a consequence or the state now,
  such as "2 of 3 servers are online". When title and controls explain the page, leave the line out.
- When a text counts, write none, one and several apart. When data loads, failed or is not allowed, never
  call it empty.
- When a page is empty, tell what belongs there and name the action that starts it. When something
  fails, tell what happened, what it means for the person's work and what to do next.
- When a term is unfamiliar, explain it at the first decision that needs it.
- Start widget tests with `tester.pumpPanel([traits], at: ...)`, never with your own app or provider
  overrides. Act through its drivers and wait with `eventually`.
