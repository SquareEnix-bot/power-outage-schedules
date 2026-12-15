import Foundation

/// Shared App Group keys + helpers for the main app and Today View widget.
enum WidgetSnapshotStore {
  static let appGroupId = "group.ua.energy.volyn.lutskOutages"
  static let snapshotKey = "lutsk_widget_snapshot_v1"
  static let fileName = "lutsk_widget_snapshot_v1.json"
  static let kind = "LutskOutagesWidget"

  static var defaults: UserDefaults {
    UserDefaults(suiteName: appGroupId) ?? .standard
  }

  static var containerURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId)
  }

  static var snapshotFileURL: URL? {
    containerURL?.appendingPathComponent(fileName)
  }

  static func load() -> WidgetSnapshot? {
    if let data = defaults.data(forKey: snapshotKey),
      let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    {
      return snap
    }
    if let url = snapshotFileURL,
      let data = try? Data(contentsOf: url),
      let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    {
      return snap
    }
    return nil
  }

  static func save(_ snapshot: WidgetSnapshot) {
    guard let data = try? JSONEncoder().encode(snapshot) else {
      NSLog("WidgetSnapshotStore encode failed")
      return
    }
    defaults.set(data, forKey: snapshotKey)
    defaults.synchronize()
    if let url = snapshotFileURL {
      do {
        try data.write(to: url, options: .atomic)
        NSLog("WidgetSnapshotStore saved file %@", url.path)
      } catch {
        NSLog("WidgetSnapshotStore file write error: %@", error.localizedDescription)
      }
    } else {
      NSLog("WidgetSnapshotStore no App Group container for %@", appGroupId)
    }
  }
}

struct WidgetSnapshot: Codable, Equatable {
  var street: String
  var house: String
  var queue: String
  /// powerOn | outage | unknown
  var status: String
  var countdownLine: String
  var inOutage: Bool
  var intervals: [String]
  var updatedAt: String

  var addressLine: String {
    let s = street.trimmingCharacters(in: .whitespacesAndNewlines)
    let h = house.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty && h.isEmpty { return "Оберіть адресу в застосунку" }
    if h.isEmpty { return s }
    return "\(s), \(h)"
  }

  var statusLabel: String {
    switch status {
    case "outage": return "Зараз: відключення"
    case "powerOn": return "Зараз: є світло"
    default: return "Статус невідомий"
    }
  }

  static let empty = WidgetSnapshot(
    street: "",
    house: "",
    queue: "",
    status: "unknown",
    countdownLine: "",
    inOutage: false,
    intervals: [],
    updatedAt: ""
  )
}
