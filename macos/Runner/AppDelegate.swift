import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var statusBar: StatusBarController?
  private let popover = NSPopover()
  private let webFetcher = VolynWebFetcher()

  override init() {
    super.init()
    popover.behavior = .transient
    popover.animates = true
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // Menu-bar app stays alive without a visible window.
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ aNotification: Notification) {
    let flutterEngine = FlutterEngine(name: "lutsk_outages", project: nil)
    flutterEngine.run(withEntrypoint: nil)

    let flutterViewController = FlutterViewController(
      engine: flutterEngine,
      nibName: nil,
      bundle: nil
    )
    RegisterGeneratedPlugins(registry: flutterEngine)

    let content = PopoverContentController(flutterViewController: flutterViewController)
    popover.contentSize = NSSize(width: 340, height: 500)
    popover.contentViewController = content

    statusBar = StatusBarController(
      popover: popover,
      messenger: flutterEngine.binaryMessenger
    )
    webFetcher.register(messenger: flutterEngine.binaryMessenger)

    // Hide the default Flutter window — UI lives in the status-item popover.
    if let window = mainFlutterWindow {
      window.orderOut(nil)
      window.close()
    }

    super.applicationDidFinishLaunching(aNotification)
  }
}
