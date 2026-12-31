part of "sidebar.dart";

class _SidebarController {
  const _SidebarController({
    required this.effectiveSize,
    required this.minSize,
    required this.maxSize,
    required this.isDragging,
    required this.shortcuts,
    required this.resize,
    required this.startDragging,
    required this.stopDragging,
  });

  final double effectiveSize;
  final double minSize;
  final double maxSize;
  final ValueNotifier<bool> isDragging;
  final List<ActionShortcut> shortcuts;
  final ValueChanged<double> resize;
  final VoidCallback startDragging;
  final VoidCallback stopDragging;
}

_SidebarController _useSidebarController(BuildContext context, WidgetRef ref) {
  final size = ref.watch(sidebarSizeProvider);
  final screenSize = MediaQuery.of(context).size;
  final maxSize = (screenSize.width * kSidebarMaxFactor).floorToDouble() - 1.0;
  final minSize = min(kSidebarMinSize, maxSize);
  final effectiveSize = size.clamp(max<double>(0.0, minSize), maxSize);
  final isDragging = useState(false);
  final resize = DimensionResizeOperation(
    getSize: () => effectiveSize,
    onSizeChange: ref.read(sidebarSizeProvider.notifier).size,
    minSize: max<double>(0.0, minSize),
    maxSize: maxSize,
  );

  void moveEdge(int direction) => resize.by(
    direction *
        (HeldCommands.biggerSteps.isHeld
            ? kSidebarResizeLargeStep
            : kSidebarResizeSmallStep),
  );
  final shortcuts = [
    ActionShortcut(
      command: SidePanelCommands.moveEdgeLeft,
      priority: -1,
      show: false,
      onInvoke: (_) => moveEdge(-1),
    ),
    ActionShortcut(
      command: SidePanelCommands.moveEdgeRight,
      priority: -1,
      show: false,
      onInvoke: (_) => moveEdge(1),
    ),
    ActionShortcut(
      command: SidePanelCommands.normalSize,
      priority: -1,
      show: effectiveSize != kSidebarDefaultSize,
      onInvoke: (_) => resize.to(kSidebarDefaultSize),
    ),
  ];

  return _SidebarController(
    effectiveSize: effectiveSize,
    minSize: minSize,
    maxSize: maxSize,
    isDragging: isDragging,
    shortcuts: shortcuts,
    resize: resize.to,
    startDragging: () => isDragging.value = true,
    stopDragging: () => isDragging.value = false,
  );
}
