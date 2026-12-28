/// What the typewriter does, by when to use it.
///
/// An act that goes on does so until it is asked for another one. An act that
/// plays once goes back to [idle] by itself. From any act it goes smoothly into
/// any other, so ask for the next one whenever it is time.
enum TypewriterAct {
  // When nothing is going on, and when somebody comes or goes.

  /// Nothing is asked of it: it breathes and looks around. For a page that only
  /// needs company, and for an empty place somebody is about to fill.
  idle,

  /// Waves with its lever, once. For the first time somebody comes here, or
  /// comes back after a while.
  greeting,

  /// Waves beside a packed suitcase, and goes on. For after signing out, or
  /// after leaving an organization.
  sayingGoodbye,

  /// Sleeps, and goes on. For a server or a page where nothing has happened for
  /// a long time. For a place that is only empty, use [idle].
  sleeping,

  /// Stretches and opens its eyes, once. For what was asleep or stopped and is
  /// starting again.
  wakingUp,

  /// Drums its keys beside an hourglass, and goes on. For waiting on a person,
  /// such as somebody who has to accept a request. For waiting on the computer,
  /// use [loading].
  waiting,

  /// Points to what stands to the right of it, and goes on. For a hint or the
  /// first step of a tour. Take the way to where what it means is.
  pointingRight,

  /// Points to what stands to the left of it, see [pointingRight].
  pointingLeft,

  /// Points to what is above it, see [pointingRight].
  pointingUp,

  /// Points to what is below it, see [pointingRight].
  pointingDown,

  /// Hides behind its paper and peeks, and goes on. For something that is
  /// covered on purpose and that a person may uncover.
  hiding,

  /// Puts on a sleep mask and whistles, and goes on. For as long as a person
  /// fills in a secret, such as a password or a token. It never peeks and does
  /// not follow the pointer.
  coveringEyes,

  // While it is busy.

  /// Types line after line, and goes on. For all work that takes a moment and
  /// has no better act of its own below.
  loading,

  /// Strikes its keys and looks up at a page that stays where it is, and goes
  /// on. For a page of your own, see [TypewriterCharacter.page].
  writing,

  /// Looks at a thought cloud, and goes on. For working something out, such as
  /// comparing versions or checking a story for mistakes.
  thinking,

  /// Looks around with a magnifying glass, and goes on. For a search that takes
  /// a moment. It ends in [found] or [nothingFound].
  searching,

  /// Files its pages in a folder, and goes on. For keeping work, such as a
  /// backup or an export.
  saving,

  /// Folds its pages into paper planes and lets them fly, and goes on. For sending work to
  /// others, such as publishing to the server or sending an invitation.
  publishing,

  /// Turns a gear with a wrench, and goes on. For an update, a repair or
  /// maintenance.
  updating,

  // When something went well.

  /// Jumps and ticks its page, once. For anything a person asked for that
  /// worked.
  succeeded,

  /// Marks a line on its page, once. For the end of [searching], and for
  /// something that was lost and is back.
  found,

  /// Dances with a party hat under confetti, and goes on. For a rare moment,
  /// such as the first story that goes live. For everyday work use [succeeded].
  celebrating,

  /// Wears sunglasses and shows a star, and goes on. For looking back on
  /// something good, such as a finished setup or a check without mistakes.
  proud,

  // When something needs attention, or went wrong.

  /// Jumps back with an exclamation mark and stares, and goes on. For news nobody asked for, such
  /// as a change somebody else just made.
  surprised,

  /// Looks at question marks, and goes on. For something that makes no sense
  /// here, such as a link to a page that does not exist.
  confused,

  /// Shows a warning on its page and trembles, and goes on. For a risk before it
  /// goes wrong, such as work that is not saved or something that cannot be
  /// undone.
  worried,

  /// Lets a shutter with a lock down over its keys and shakes its head, and goes
  /// on. For what this person may not
  /// open or change.
  locked,

  /// Lets a moth out of its empty page and shrugs, and goes on. For a search or
  /// a filter without results.
  nothingFound,

  /// One of its keys jumps out and it stays sad. For something that was tried
  /// and went wrong.
  failed,

  /// Sits under a rain cloud, and goes on. For something that is gone or over
  /// and that trying again does not bring back.
  sad,

  /// Sits in the dark with its plug out of the wall, and goes on. For a lost
  /// connection that nothing is being done about yet.
  disconnected,

  /// Tries to get its plug back into the wall and misses the socket each time,
  /// and goes on. For making a lost connection again.
  reconnecting,
}
