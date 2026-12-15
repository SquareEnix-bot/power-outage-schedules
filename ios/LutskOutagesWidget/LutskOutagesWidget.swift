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
        .containerBackground(for: .widget) {
          Color.clear
        }
    }
    .configurationDisplayName("Луцьк — відключення")
    .description("Статус світла, countdown і таймлайн. Додайте на Today View (свайп вліво).")
    .supportedFamilies([.systemSmall, .systemMedium])
    .contentMarginsDisabled()
  }
}

struct LutskWidgetView: View {
  @Environment(\.widgetFamily) private var family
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
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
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
          .font(.subheadline.weight(.bold))
          .foregroundStyle(statusColor)
          .lineLimit(1)

        if !snap.countdownLine.isEmpty {
          Text(snap.countdownLine)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(snap.inOutage ? statusColor : .primary)
            .lineLimit(2)
            .minimumScaleFactor(0.9)
        }
      }

      Spacer(minLength: 10)

      VStack(alignment: .leading, spacing: 8) {
        if !snap.intervals.isEmpty {
          MiniDayTimeline(intervals: snap.intervals)
            .frame(height: 8)
        }

        if !chipLabels.isEmpty {
          // Single row only — never wrap mid-label ("06:00→08:3" / "0").
          singleLineChips
        }
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var singleLineChips: some View {
    HStack(spacing: 6) {
      ForEach(Array(chipLabels.enumerated()), id: \.offset) { _, label in
        Text(label)
          .font(.system(size: family == .systemSmall ? 10 : 11, weight: .semibold))
          .foregroundStyle(Color(red: 0.84, green: 0.27, blue: 0.27))
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
          .padding(.horizontal, 7)
          .padding(.vertical, 4)
          .background(
            Capsule()
              .fill(Color(red: 0.84, green: 0.27, blue: 0.27).opacity(0.16))
          )
      }
      Spacer(minLength: 0)
    }
    // Clip overflow instead of wrapping broken fragments.
    .frame(maxWidth: .infinity, alignment: .leading)
    .clipped()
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
