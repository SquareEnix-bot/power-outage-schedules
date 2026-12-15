import Cocoa
import FlutterMacOS

final class PopoverContentController: NSViewController {
  private let flutterViewController: FlutterViewController
  /// Matches AppDelegate starter; Flutter replaces this after settled measure.
  private var fittedSize = NSSize(width: 400, height: 360)

  init(flutterViewController: FlutterViewController) {
    self.flutterViewController = flutterViewController
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    preferredContentSize = fittedSize
    view = NSView(frame: NSRect(origin: .zero, size: fittedSize))
    // Match Flutter dark surface so any transient letterbox isn't pure black.
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor(calibratedRed: 0.102, green: 0.114, blue: 0.129, alpha: 1).cgColor
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    addChild(flutterViewController)
    let flutterView = flutterViewController.view
    flutterView.translatesAutoresizingMaskIntoConstraints = true
    flutterView.autoresizingMask = [.width, .height]
    flutterView.frame = view.bounds
    view.addSubview(flutterView)
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  /// Drive preferredContentSize, hosting frame, and Flutter surface together.
  func applyFittedSize(_ size: NSSize) {
    fittedSize = size
    preferredContentSize = size
    view.setFrameSize(size)
    // Frame-based resize keeps the Flutter surface pinned to (0,0) — Auto
    // Layout constraints intermittently left a translucent gap at the top
    // when contentSize changed around popover show.
    flutterViewController.view.frame = view.bounds
    view.needsLayout = true
    view.layoutSubtreeIfNeeded()
  }
}
