import "package:typewriter_panel/typewriter_panel.dart";

/// What a person can send us, so we find their problem in our records.
extension SupportDetails on WidgetRef {
  /// The details as text, with what the [problem] adds first, and the moment it
  /// happened [at].
  ///
  /// Everything in here is an identifier or a fixed word. No name, email or
  /// token, and never the text of an error, because that can hold any of them.
  String supportDetails({List<String> problem = const [], DateTime? at}) {
    final user = read(authSessionProvider).value?.user;
    return [
      ...problem,
      "Panel: ${AppConfig.version}",
      "Platform: ${kIsWeb ? "web on " : ""}${defaultTargetPlatform.name}",
      if (user != null) "User: ${user.sub}",
      if (read(organizationIdProvider) case final organization?)
        "Organization: ${organization.id}",
      if (read(realmIdProvider) case final realm?) "Realm: ${realm.id}",
      "Time: ${(at ?? clock.now()).toUtc().toIso8601String()}",
    ].join("\n");
  }

  /// Copies [supportDetails] and says so.
  Future<void> copySupportDetails(
    BuildContext context, {
    List<String> problem = const [],
  }) async {
    try {
      await Clipboard.setData(
        ClipboardData(text: supportDetails(problem: problem)),
      );
      if (!context.mounted) return;
      Notices.of(context).done("Support details copied");
    } on Object catch (_) {
      if (!context.mounted) return;
      Notices.of(context).problem("Could not copy the support details.");
    }
  }
}

/// Copies the support details for whatever below asks with a
/// [CopySupportDetailsIntent], such as a failed search command.
class OffersSupportDetails extends ConsumerWidget {
  const OffersSupportDetails({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Actions(
    actions: {
      CopySupportDetailsIntent: CallbackAction<CopySupportDetailsIntent>(
        onInvoke: (intent) =>
            ref.copySupportDetails(context, problem: intent.details),
      ),
    },
    child: child,
  );
}
