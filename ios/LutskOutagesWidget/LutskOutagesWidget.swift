import WidgetKit
import SwiftUI

struct LutskOutagesProvider: TimelineProvider {
  func placeholder(in context: Context) -> LutskEntry {
    LutskEntry(date: Date(), snapshot: .preview)
  }

  func getSnapshot(in context: Context, completion: @escaping (LutskEntry) -> Void) {
    completion(LutskEntry(date: Date(), snapshot: WidgetSnapshotStore.load() ?? .preview))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<LutskEntry>) -> Void) {
    let snap = WidgetSnapshotStore.load() ?? .empty
    let entry = LutskEntry(date: Date(), snapshot: snap)
    // Refresh often enough for countdown; app also pushes reloads on data change.
    let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
    completion(Timeline(entries: [entry], policy: .after(next)))
  }
}

struct LutskEntry: TimelineEntry {
  let date: Date
  let snapshot: WidgetSnapshot
}

struct LutskOutagesWidget: Widget {
  let kind = WidgetSnapshotStore.kind

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: LutskOutagesProvider()) { entry in
      LutskWidgetView(entry: entry)
    }
    .configurationDisplayName("Луцьк — відключення")
    .description("Статус світла, countdown і таймлайн. Додайте на Today View (свайп вліво).")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct LutskWidgetView: View {
  var entry: LutskEntry

  private var snap: WidgetSnapshot { entry.snapshot }

  private var statusColor: Color {
    switch snap.status {
    case "outage": return Color(red: 0.84, green: 0.27, blue: 0.27)
    case "powerOn": return Color(red: 0.18, green: 0.62, blue: 0.39)
    default: return Color.secondary
    }
  }

  private var chipLabels: [String] {
    snap.intervals.compactMap { raw in
      let parts = raw
        .replacingOccurrences(of: " ", with: "")
        .split(separator: "-")
      guard parts.count == 2 else { return nil }
      return "\(parts[0])→\(parts[1])"
    }
  }

  var body: some View {
    // Flat content on widget background — no nested card/box.
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .center, spacing: 6) {
        Text("Луцьк")
          .font(.headline.weight(.bold))
          .foregroundStyle(.primary)
        Spacer(minLength: 4)
        Circle()
          .fill(statusColor)
          .frame(width: 9, height: 9)
      }

      Text(snap.statusLabel)
        .font(.caption.weight(.bold))
        .foregroundStyle(statusColor)
        .lineLimit(1)

      if !snap.countdownLine.isEmpty {
        Text(snap.countdownLine)
          .font(.caption.weight(.semibold))
          .foregroundStyle(snap.inOutage ? statusColor : .primary)
          .lineLimit(2)
          .minimumScaleFactor(0.85)
      }

      if !snap.intervals.isEmpty {
        MiniDayTimeline(intervals: snap.intervals)
          .frame(height: 7)
          .padding(.top, 1)
      }

      if !chipLabels.isEmpty {
        // Outage window chips (e.g. 06:00→08:30) — no legend.
        chipsFlow
          .padding(.top, 1)
      }

      Spacer(minLength: 0)
    }
    .padding(12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(red: 0.10, green: 0.11, blue: 0.13))
  }

  private var chipsFlow: some View {
    // Simple wrapping via LazyVGrid for WidgetKit (no FlowLayout on older OS).
    let columns = [GridItem(.adaptive(minimum: 72), spacing: 4)]
    return LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
      ForEach(Array(chipLabels.enumerated()), id: \.offset) { _, label in
        Text(label)
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(Color(red: 0.84, green: 0.27, blue: 0.27))
          .padding(.horizontal, 6)
          .padding(.vertical, 3)
          .background(
            Capsule()
              .fill(Color(red: 0.84, green: 0.27, blue: 0.27).opacity(0.16))
          )
      }
    }
  }
}

/// Compact 00:00–24:00 bar: green = power, red = outage.
struct MiniDayTimeline: View {
  let intervals: [String]

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color(red: 0.18, green: 0.62, blue: 0.39).opacity(0.85))
        ForEach(Array(parsed.enumerated()), id: \.offset) { _, range in
          let x = CGFloat(range.start) / (24 * 60) * width
          let w = max(2, CGFloat(range.end - range.start) / (24 * 60) * width)
          Capsule()
            .fill(Color(red: 0.84, green: 0.27, blue: 0.27))
            .frame(width: w)
            .offset(x: x)
        }
      }
    }
  }

  private var parsed: [(start: Int, end: Int)] {
    intervals.compactMap { raw -> (Int, Int)? in
      let parts = raw
        .replacingOccurrences(of: " ", with: "")
        .split(separator: "-")
      guard parts.count == 2,
        let a = minutes(String(parts[0])),
        let b = minutes(String(parts[1])),
        b > a
      else { return nil }
      return (a, b)
    }
  }

  private func minutes(_ clock: String) -> Int? {
    let bits = clock.split(separator: ":")
    guard bits.count == 2, let h = Int(bits[0]), let m = Int(bits[1]) else { return nil }
    return h * 60 + m
  }
}

extension WidgetSnapshot {
  static let preview = WidgetSnapshot(
    street: "Бібліотечна",
    house: "1",
    queue: "3.2",
    status: "powerOn",
    countdownLine: "До відключення: 2 год 15 хв",
    inOutage: false,
    intervals: ["06:00-08:30", "12:00-15:00", "18:00-21:00"],
    updatedAt: ISO8601DateFormatter().string(from: Date())
  )
}

#if DEBUG
struct LutskOutagesWidget_Previews: PreviewProvider {
  static var previews: some View {
    LutskWidgetView(entry: LutskEntry(date: Date(), snapshot: .preview))
      .previewContext(WidgetPreviewContext(family: .systemSmall))
    LutskWidgetView(entry: LutskEntry(date: Date(), snapshot: .preview))
      .previewContext(WidgetPreviewContext(family: .systemMedium))
  }
}
#endif
