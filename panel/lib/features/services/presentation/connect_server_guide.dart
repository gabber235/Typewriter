import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "connect_server_scene.dart";

/// Where a person is on the way to a connected server.
enum ConnectServerStep { install, start, token, connected }

/// Opens the [ConnectServerGuide] over the page.
Future<void> showConnectServerGuide(BuildContext context) =>
    showAdvancedDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(
              dialog.isMobile ? dialog.spacing.space4 : dialog.spacing.space8,
            ),
            child: ConnectServerGuide(onDone: () => Navigator.pop(dialog)),
          ),
        ),
      ),
    );

/// Takes a person from nothing to a server that is connected to the open
/// organization, one step at a time, next to a picture of what they see on
/// their own server meanwhile.
///
/// The steps are only an order to read in: each can be opened at any time, so
/// somebody with a token at hand goes straight to it.
class ConnectServerGuide extends HookWidget {
  const ConnectServerGuide({required this.onDone, this.onConnected, super.key});

  /// Leaves the guide once a server is connected.
  final VoidCallback onDone;

  /// A server was accepted, and the guide still tells about it.
  final VoidCallback? onConnected;

  static final _installation = Uri.parse(
    "https://docs.typewritermc.com/docs/getting-started/installation",
  );

  @override
  Widget build(BuildContext context) {
    final step = useState(ConnectServerStep.install);
    final server = useState<skir.BindServiceResponse_Success?>(null);
    final spacing = context.spacing;
    final texts = Theme.of(context).textTheme;

    Widget next(String label, ConnectServerStep to) => Button(
      label: label,
      strength: ButtonStrength.solid,
      onPressed: () => step.value = to,
    );
    final skip = Button(
      label: "I already have a token",
      strength: ButtonStrength.plain,
      onPressed: () => step.value = ConnectServerStep.token,
    );

    final steps = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text("Connect a server", style: texts.headlineSmall),
        ),
        SizedBox(height: spacing.space1),
        Text(
          "You need access to your server's files and its console.",
          style: texts.bodyMedium?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
        SizedBox(height: spacing.space5),
        _Step(
          step: ConnectServerStep.install,
          current: step,
          title: "Install Typewriter",
          children: [
            const Text(
              "Put the Typewriter .jar file in your server's plugins folder.",
            ),
            _Choices([
              next("I added the plugin", ConnectServerStep.start),
              Button(
                label: "Installation guide",
                icon: const Icon(Icons.open_in_new),
                strength: ButtonStrength.plain,
                onPressed: _installation.launchExternally,
              ),
              skip,
            ]),
          ],
        ),
        _Step(
          step: ConnectServerStep.start,
          current: step,
          title: "Start or restart your server",
          children: [
            const Text(
              "Look for \"Registration Token\" in your server's console.",
            ),
            _Choices([next("I found the token", ConnectServerStep.token)]),
          ],
        ),
        _Step(
          step: ConnectServerStep.token,
          current: step,
          title: "Enter the token",
          children: [
            const Text("Paste the token or the whole console line to connect."),
            _TokenEntry(
              onConnected: (connected) {
                server.value = connected;
                step.value = ConnectServerStep.connected;
                onConnected?.call();
              },
            ),
          ],
        ),
      ],
    );

    final scene = _ServerScene(step: step.value);
    return LayoutBuilder(
      builder: (context, place) {
        final wide = place.maxWidth >= 680;
        final told = AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: switch (server.value) {
            final connected? => _Connected(server: connected, onDone: onDone),
            null => steps,
          },
        );
        if (!wide) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: spacing.space5,
            children: [told, scene],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: spacing.space8,
          children: [
            Expanded(child: told),
            Expanded(child: scene),
          ],
        );
      },
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices(this.buttons);

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space1,
    runSpacing: context.spacing.space1,
    children: buttons,
  );
}

/// One step. Only the current one shows what to do.
class _Step extends StatelessWidget {
  const _Step({
    required this.step,
    required this.current,
    required this.title,
    required this.children,
  });

  final ConnectServerStep step;
  final ValueNotifier<ConnectServerStep> current;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final texts = Theme.of(context).textTheme;
    final open = current.value == step;
    final done = current.value.index > step.index;
    final told = open
        ? Padding(
            // Under the title, not under its number.
            padding: EdgeInsets.fromLTRB(
              spacing.space2 + _StepMark.size + spacing.space3,
              0,
              0,
              spacing.space4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: spacing.space3,
              children: children,
            ),
          )
        : const SizedBox(width: double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Pressable(
          label: title,
          selected: open,
          onPressed: () => current.value = step,
          child: Padding(
            padding: EdgeInsets.all(spacing.space2),
            child: Row(
              spacing: spacing.space3,
              children: [
                _StepMark(number: step.index + 1, open: open, done: done),
                Expanded(
                  child: Text(
                    title,
                    style: texts.titleMedium?.copyWith(
                      color: open
                          ? null
                          : Surface.secondaryForegroundOf(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (MediaQuery.disableAnimationsOf(context))
          told
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: told,
          ),
      ],
    );
  }
}

class _StepMark extends StatelessWidget {
  const _StepMark({
    required this.number,
    required this.open,
    required this.done,
  });

  static const size = 28.0;

  final int number;
  final bool open;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SurfaceContainer(
      duration: const Duration(milliseconds: 220),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: open ? colors.brand : colors.surfaceEmphasized,
      ),
      child: Center(
        child: ElasticSwitcher(
          child: done
              ? Icon(
                  key: const ValueKey("done"),
                  Icons.check,
                  size: 16,
                  color: colors.contentSuccess,
                )
              : Text(
                  "$number",
                  key: const ValueKey("number"),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
        ),
      ),
    );
  }
}

/// Takes the token, and connects as soon as it is whole.
class _TokenEntry extends HookConsumerWidget {
  const _TokenEntry({required this.onConnected});

  final ValueChanged<skir.BindServiceResponse_Success> onConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final token = useTextEditingController();
    final connect = useButtonController();
    final complaint = useState<String?>(null);

    Future<void> bind() async {
      if (token.text.length != _TokenFormatter.length) {
        complaint.value = "Enter all 10 characters of the token.";
        return;
      }
      complaint.value = null;
      final organization = ref.read(organizationIdProvider);
      if (organization == null) throw ApiException.noOrganization();
      final repository = ref.read(
        serviceResourceRepositoryProvider(organization),
      );
      final response = await ref
          .read(localWorkControllerProvider)
          .execute(repository.bind(token.text));
      if (!context.mounted) return;
      switch (response) {
        case skir.BindServiceResponse_successWrapper(:final value):
          onConnected(value);
        case skir.BindServiceResponse_invalidRegistrationTokenErrorWrapper():
          complaint.value =
              "That token did not work. Try the latest one in the console.";
        default:
          response.requireAcceptedBinding();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        EditorTextField(
          controller: token,
          autofocus: true,
          semanticLabel: "Registration token",
          entry: const TextEntry(
            capitalization: TextCapitalization.characters,
            suggestions: false,
            formatters: [_TokenFormatter()],
          ),
          look: FieldLook(
            leading: const Icon(Icons.key),
            error: complaint.value,
            shape: FieldShape(
              text: Theme.of(context).textTheme.titleLarge!.technical
                  .copyWith(letterSpacing: 6),
            ),
          ),
          onChanged: (text) {
            complaint.value = null;
            if (text.length == _TokenFormatter.length) connect.press();
          },
          onSubmitted: (_) => connect.press(),
        ),
        Button(
          label: "Connect",
          strength: ButtonStrength.solid,
          busyLabel: "Connecting",
          controller: connect,
          onPressed: bind,
        ),
      ],
    );
  }
}

/// Keeps what a token can hold, and finds the token in a pasted line.
class _TokenFormatter extends TextInputFormatter {
  const _TokenFormatter();

  static const length = 10;
  static final _whole = RegExp(
    "(?<![A-Za-z0-9])[A-Z0-9]{$length}(?![A-Za-z0-9])",
  );
  static final _other = RegExp("[^A-Z0-9]");

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    String clean(String text) => text.toUpperCase().replaceAll(_other, "");
    final found = _whole.firstMatch(newValue.text)?.group(0);
    final text = found ?? clean(newValue.text);
    final kept = text.substring(0, min(text.length, length));
    final cursor = newValue.selection.isValid && found == null
        ? clean(newValue.selection.textBefore(newValue.text)).length
        : kept.length;
    return TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: min(cursor, kept.length)),
    );
  }
}

/// The end of the guide: which server came in, and whether it is there.
class _Connected extends ConsumerWidget {
  const _Connected({required this.server, required this.onDone});

  final skir.BindServiceResponse_Success server;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = Theme.of(context).textTheme;
    final name = server.serviceName?.formatted ?? "Your server";
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            "$name is now part of this organization",
            style: texts.headlineSmall,
          ),
        ),
        Text(
          "Select the server to choose what runs on it.",
          style: texts.bodyMedium?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
        SizedBox(height: context.spacing.space1),
        Button(
          label: "Show servers",
          strength: ButtonStrength.solid,
          autofocus: true,
          onPressed: onDone,
        ),
      ],
    );
  }
}
