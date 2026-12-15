import Flutter
import Foundation
import WidgetKit

/// Dart → native bridge: write Today View widget snapshot + reload timelines.
final class WidgetBridge {
  static let channelName = "ua.energy.volyn.lutsk_outages/widget"

  private var channel: FlutterMethodChannel?

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "gone", message: "bridge deallocated", details: nil))
        return
      }
      switch call.method {
      case "updateSnapshot":
        self.updateSnapshot(call.arguments, result: result)
      case "reload":
        self.reloadTimelines()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func updateSnapshot(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let args = arguments as? [String: Any] else {
      result(FlutterError(code: "bad_args", message: "expected map", details: nil))
      return
    }
    let snapshot = WidgetSnapshot(
      street: (args["street"] as? String) ?? "",
      house: (args["house"] as? String) ?? "",
      queue: (args["queue"] as? String) ?? "",
      status: (args["status"] as? String) ?? "unknown",
      countdownLine: (args["countdownLine"] as? String) ?? "",
      inOutage: (args["inOutage"] as? Bool) ?? false,
      intervals: (args["intervals"] as? [String]) ?? [],
      updatedAt: (args["updatedAt"] as? String)
        ?? ISO8601DateFormatter().string(from: Date())
    )
    WidgetSnapshotStore.save(snapshot)
    reloadTimelines()
    result(nil)
  }

  private func reloadTimelines() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.kind)
      WidgetCenter.shared.reloadAllTimelines()
    }
  }
}
