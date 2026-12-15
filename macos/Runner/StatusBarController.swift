import AppKit
import FlutterMacOS

enum PowerStatusIcon {
  case unknown
  case powerOn
  case outage
}

final class StatusBarController {
  private var statusItem: NSStatusItem
  private var popover: NSPopover
  private var status: PowerStatusIcon = .unknown
  private let channel: FlutterMethodChannel?

  init(popover: NSPopover, messenger: FlutterBinaryMessenger?) {
    self.popover = popover
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    if let messenger {
      channel = FlutterMethodChannel(
        name: "ua.energy.volyn.lutsk_outages/status_bar",
        binaryMessenger: messenger
      )
      channel?.setMethodCallHandler { [weak self] call, result in
        guard let self else {
          result(FlutterMethodNotImplemented)
          return
        }
        switch call.method {
        case "setPowerStatus":
          let raw = call.arguments as? String ?? "unknown"
          self.applyStatus(Self.parse(raw))
          result(nil)
        case "setPopoverContentSize":
          guard
            let args = call.arguments as? [String: Any],
            let width = Self.doubleValue(args["width"]),
            let height = Self.doubleValue(args["height"])
          else {
            result(
              FlutterError(
                code: "bad_args",
                message: "width/height required",
                details: nil
              )
            )
            return
          }
          let size = NSSize(
            width: max(320, min(width, 480)),
            // Keep in sync with Flutter `_popoverMaxHeight`.
            height: max(120, min(height, 640))
          )
          DispatchQueue.main.async {
            self.applyPopoverSize(size)
          }
          result(nil)
        case "quit":
          NSApp.terminate(nil)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    } else {
      channel = nil
    }

    if let button = statusItem.button {
      button.image = Self.makeBoltImage(color: .systemGray)
      button.image?.isTemplate = false
      button.toolTip = "Луцьк — графік відключень"
      button.action = #selector(togglePopover(_:))
      button.target = self
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }
  }

  func applyStatus(_ status: PowerStatusIcon) {
    self.status = status
    guard let button = statusItem.button else { return }
    let color: NSColor
    switch status {
    case .powerOn:
      color = NSColor(calibratedRed: 0.18, green: 0.62, blue: 0.39, alpha: 1)
      button.toolTip = "Луцьк: є світло"
    case .outage:
      color = NSColor(calibratedRed: 0.84, green: 0.27, blue: 0.27, alpha: 1)
      button.toolTip = "Луцьк: планове відключення"
    case .unknown:
      color = .systemGray
      button.toolTip = "Луцьк — графік відключень"
    }
    button.image = Self.makeBoltImage(color: color)
    button.image?.isTemplate = false
  }

  func showPopover() {
    guard let button = statusItem.button else { return }
    if !popover.isShown {
      popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
      popover.contentViewController?.view.window?.makeKey()
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  @objc private func togglePopover(_ sender: AnyObject?) {
    guard statusItem.button != nil else { return }
    if popover.isShown {
      popover.performClose(sender)
    } else {
      showPopover()
    }
  }

  private static func parse(_ raw: String) -> PowerStatusIcon {
    switch raw {
    case "powerOn":
      return .powerOn
    case "outage":
      return .outage
    default:
      return .unknown
    }
  }

  private func applyPopoverSize(_ size: NSSize) {
    let wasAnimating = popover.animates
    popover.animates = false
    if let content = popover.contentViewController as? PopoverContentController {
      content.applyFittedSize(size)
    } else {
      popover.contentViewController?.preferredContentSize = size
      popover.contentViewController?.view.setFrameSize(size)
    }
    // Assigning contentSize is what actually shrinks the NSPopover chrome.
    popover.contentSize = size
    popover.animates = wasAnimating
    NSLog(
      "lutsk_outages: popover contentSize → %.0fx%.0f",
      size.width,
      size.height
    )
  }

  private static func doubleValue(_ raw: Any?) -> Double? {
    if let v = raw as? Double { return v }
    if let v = raw as? NSNumber { return v.doubleValue }
    if let v = raw as? Int { return Double(v) }
    return nil
  }

  static func makeBoltImage(color: NSColor, size: CGFloat = 18) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    color.setFill()
    let path = NSBezierPath()
    // Compact lightning bolt matching menu-bar density.
    path.move(to: NSPoint(x: size * 0.58, y: size * 0.92))
    path.line(to: NSPoint(x: size * 0.30, y: size * 0.50))
    path.line(to: NSPoint(x: size * 0.48, y: size * 0.50))
    path.line(to: NSPoint(x: size * 0.38, y: size * 0.08))
    path.line(to: NSPoint(x: size * 0.70, y: size * 0.54))
    path.line(to: NSPoint(x: size * 0.52, y: size * 0.54))
    path.close()
    path.fill()
    image.unlockFocus()
    image.isTemplate = false
    return image
  }
}
