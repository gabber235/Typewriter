import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/support/film/film.dart";
import "package:widgetbook_workspace/support/film/film_bar.dart";
import "package:widgetbook_workspace/support/film/film_time.dart";

/// Shows a [film] with a bar below it to go through it.
class FilmStage extends StatefulWidget {
  const FilmStage({
    required this.film,
    required this.time,
    required this.buildWorld,
    required this.builder,
    super.key,
  });

  final Film film;
  final FilmTime time;
  final World Function() buildWorld;

  /// The panel over a world.
  final Widget Function(World world) builder;

  @override
  State<FilmStage> createState() => _FilmStageState();
}

class _FilmStageState extends State<FilmStage> {
  final _picture = GlobalKey();
  FilmReel? _reel;

  /// What showed before it went to another moment. It stays until that is there.
  ui.Image? _cover;
  bool _barHasKeys = false;

  @override
  void initState() {
    super.initState();
    // The film before this one only ends with this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reel = FilmReel(
        film: widget.film,
        buildWorld: widget.buildWorld,
        time: widget.time,
      )..addListener(_changed);
      setState(() => _reel = reel);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _reel?.dispose();
    _cover?.dispose();
    super.dispose();
  }

  void _changed() {
    final reel = _reel;
    if (reel == null || !mounted) return;
    setState(() {
      if (!reel.covers) {
        _cover?.dispose();
        _cover = null;
      } else {
        _cover ??= _shown();
      }
    });
  }

  ui.Image? _shown() {
    final picture = _picture.currentContext?.findRenderObject();
    if (picture is! RenderRepaintBoundary || !picture.hasSize) return null;
    // It has nothing to give before it was painted.
    if (picture.debugLayer == null && kDebugMode) return null;
    if (kDebugMode && picture.debugNeedsPaint) return null;
    return picture.toImageSync(
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reel = _reel;
    if (reel == null) return const SizedBox.expand();
    final cover = _cover;
    // The names of the buttons float above the panel.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay.wrap(child: _stage(context, reel, cover)),
    );
  }

  Widget _stage(BuildContext context, FilmReel reel, ui.Image? cover) {
    return Column(
      children: [
        Expanded(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: cover == null ? 1 : 0,
                  child: _Picture(
                    key: _picture,
                    time: widget.time,
                    child: TickerMode(
                      enabled: reel.runs,
                      // The page asks for the keys at every start.
                      child: ExcludeFocus(
                        excluding: _barHasKeys,
                        child: switch (reel.world) {
                          final world? => KeyedSubtree(
                            key: ValueKey(reel.starts),
                            child: widget.builder(world),
                          ),
                          null => const SizedBox.expand(),
                        },
                      ),
                    ),
                  ),
                ),
                if (cover != null) RawImage(image: cover, fit: BoxFit.fill),
              ],
            ),
          ),
        ),
        FilmBar(
          reel: reel,
          onFocusChange: (has) => setState(() => _barHasKeys = has),
        ),
      ],
    );
  }
}

class _Picture extends SingleChildRenderObjectWidget {
  const _Picture({required this.time, required super.child, super.key});

  final FilmTime time;

  @override
  FilmPicture createRenderObject(BuildContext context) =>
      time.picture = FilmPicture();

  @override
  void didUnmountRenderObject(FilmPicture renderObject) {
    if (time.picture == renderObject) time.picture = null;
  }
}
