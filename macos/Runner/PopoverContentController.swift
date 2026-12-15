import Cocoa
import FlutterMacOS

final class PopoverContentController: NSViewController {
  private let flutterViewController: FlutterViewController
  private var fittedSize = NSSize(width: 400, height: 300)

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
    view.addSubview(flutterViewController.view)
    flutterViewController.view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      flutterViewController.view.topAnchor.constraint(equalTo: view.topAnchor),
      flutterViewController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      flutterViewController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      flutterViewController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  /// Drive both preferredContentSize and the hosting view frame.
  func applyFittedSize(_ size: NSSize) {
    fittedSize = size
    preferredContentSize = size
    view.setFrameSize(size)
    view.needsLayout = true
    view.layoutSubtreeIfNeeded()
  }
}
