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
    // Avoid size animation fighting measured content height updates.
    popover.animates = false
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // Menu-bar app stays alive without a visible window.
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ aNotification: Notification) {
    // Use the single FlutterViewController created by MainFlutterWindow so
    // Dart MethodChannels and native handlers share the same engine/messenger.
    // (A second FlutterEngine caused MissingPluginException on web_fetch.)
    guard
      let window = mainFlutterWindow,
      let flutterViewController = window.contentViewController as? FlutterViewController
    else {
      NSLog("lutsk_outages: missing MainFlutterWindow FlutterViewController")
      super.applicationDidFinishLaunching(aNotification)
      return
    }

    let messenger = flutterViewController.engine.binaryMessenger

    let content = PopoverContentController(flutterViewController: flutterViewController)
    // Modest starter only until Flutter’s settled intrinsic measure lands
    // (initState + each open). Avoid the tall 480 starter that raced remasure
    // and left a translucent empty cavern above content.
    popover.contentSize = NSSize(width: 400, height: 360)
    popover.contentViewController = content

    // Register before the Flutter UI starts fetching in HomeScreen.initState.
    webFetcher.register(messenger: messenger)

    statusBar = StatusBarController(popover: popover, messenger: messenger)

    // Detach from the default window — UI lives in the status-item popover.
    window.contentViewController = nil
    window.orderOut(nil)
    window.close()

    super.applicationDidFinishLaunching(aNotification)
  }
}
