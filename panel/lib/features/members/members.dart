/// The people of an organization: its members, whoever wants to join, and the
/// links that let someone in.
///
/// The application providers own the observed projections. The operations and
/// the inspector submit prepared repository commands through shared local work.
/// Which of them is selected belongs to the shared selection.
library;

export "application/application.dart";
export "presentation/presentation.dart";
