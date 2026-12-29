import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/catalog.dart";
import "package:widgetbook_workspace/support/film/film_time.dart";
import "package:widgetbook_workspace/support/story_keyboard.dart";

void main() {
  FilmBinding.ensureInitialized();
  Animate.restartOnHotReload = true;
  debugTracePostFrameCallbacks = true;

  runApp(const TypewriterWidgetbook());
}

@widgetbook.App()
class TypewriterWidgetbook extends StatelessWidget {
  const TypewriterWidgetbook({super.key});

  @override
  Widget build(BuildContext context) {
    final darkTheme = WidgetbookTheme(
      name: "Dark",
      data: buildTheme(Brightness.dark),
    );
    final lightTheme = WidgetbookTheme(
      name: "Light",
      data: buildTheme(Brightness.light),
    );

    return CatalogKeyboard(
      child: Widgetbook.material(
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse},
        ),
        addons: [
          ViewportAddon([
            Viewports.none,
            IosViewports.iPhone13,
            IosViewports.iPad,
            AndroidViewports.samsungGalaxyNote20,
            AndroidViewports.largeTablet,
            LinuxViewports.desktop,
            ViewportData(
              name: "Ultra Wide Desktop",
              width: 3440,
              height: 1440,
              pixelRatio: 2,
              platform: TargetPlatform.windows,
            ),
          ]),
          InspectorAddon(),
          // The panel themes come from its material library, which widgetbook's
          // material addon does not know, so the addon installs them itself.
          ThemeAddon<ThemeData>(
            themes: [darkTheme, lightTheme],
            themeBuilder: (context, theme, child) => Theme(
              data: theme,
              child: ColoredBox(
                color: theme.scaffoldBackgroundColor,
                child: DefaultTextStyle(
                  style: theme.textTheme.bodyMedium!,
                  child: child,
                ),
              ),
            ),
            initialTheme:
                SchedulerBinding
                        .instance
                        .platformDispatcher
                        .platformBrightness ==
                    Brightness.dark
                ? darkTheme
                : lightTheme,
          ),
          AlignmentAddon(),
          ZoomAddon(),
          // ignore: experimental_member_use
          TimeDilationAddon(),
        ],
        // Every story brings the real panel app through its `Story`, which
        // follows the theme chosen here.
        appBuilder: (context, child) {
          return child;
        },
        directories: catalog,
      ),
    );
  }
}
