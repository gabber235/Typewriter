import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var parkedWatch: ParkedWindowWatch?
  private var bar: WindowBar?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    parkedWatch = ParkedWindowWatch(
      window: self, messenger: flutterViewController.engine.binaryMessenger)
    bar = WindowBar(window: self, flutter: flutterViewController)

    super.awakeFromNib()
  }

  override func sendEvent(_ event: NSEvent) {
    if bar?.takes(event) != true { super.sendEvent(event) }
  }
}
