part of "sidebar.dart";

/// Owns the sidebar width used by desktop layout and keyboard resizing, which
/// stays as a person left it on this device.
///
/// The width is [kSidebarDefaultSize] until then. Calls to [size] enforce the
/// global minimum; the controller applies the viewport specific maximum before
/// writing a value here.
@riverpod
class SidebarSize extends _$SidebarSize {
  static const storageKey = "sidebar_width";

  @override
  double build() {
    final saved = ref.watch(deviceStorageProvider).getItem(storageKey);
    final width = double.tryParse(saved ?? "");
    return width == null || !width.isFinite
        ? kSidebarDefaultSize
        : max(width, kSidebarMinSize);
  }

  /// Stores a width after enforcing the minimum sidebar size.
  void size(double size) {
    state = max(size, kSidebarMinSize);
    ref.read(deviceStorageProvider).setItem(storageKey, "$state");
  }
}
