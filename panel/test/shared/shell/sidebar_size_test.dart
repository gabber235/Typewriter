import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  double kept(FakeLocalStorage storage) => ProviderContainer.test(
    overrides: [deviceStorageProvider.overrideWithValue(storage)],
  ).read(sidebarSizeProvider);

  test("the sidebar is as wide as a person left it", () {
    final storage = FakeLocalStorage();
    expect(kept(storage), kSidebarDefaultSize);
    ProviderContainer.test(
      overrides: [deviceStorageProvider.overrideWithValue(storage)],
    ).read(sidebarSizeProvider.notifier).size(320);
    expect(kept(storage), 320);
  });

  test("a width that makes no sense is the normal one", () {
    for (final width in ["wide", "NaN"]) {
      expect(
        kept(FakeLocalStorage({SidebarSize.storageKey: width})),
        kSidebarDefaultSize,
      );
    }
  });
}
