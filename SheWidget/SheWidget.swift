import WidgetKit
import SwiftUI
import ActivityKit

struct SheEntry: TimelineEntry {
    var date: Date
    var place: String
    var battery: Int
    var status: String
}

struct SheProvider: TimelineProvider {
    func placeholder(in context: Context) -> SheEntry {
        SheEntry(date: Date(), place: "佘", battery: -1, status: "无")
    }
    func getSnapshot(in context: Context, completion: @escaping (SheEntry) -> Void) {
        completion(readEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SheEntry>) -> Void) {
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date())!
        completion(Timeline(entries: [readEntry()], policy: .after(next)))
    }
    private func readEntry() -> SheEntry {
        let d = UserDefaults(suiteName: "group.com.nanxi.zaiyiqi")
        return SheEntry(date: Date(),
                        place: d?.string(forKey: "widgetPlace") ?? "打开佘更新位置",
                        battery: d?.object(forKey: "widgetBattery") as? Int ?? -1,
                        status: d?.string(forKey: "widgetStatus") ?? "无")
    }
}

struct SheWidgetView: View {
    var entry: SheEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                Text("佘").font(.headline.bold())
                Spacer()
                if entry.battery >= 0 {
                    Text("\(entry.battery)%").font(.subheadline.bold())
                }
            }
            Text(entry.place).font(.subheadline).lineLimit(2)
            if entry.status != "无" {
                Text(entry.status).font(.caption).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(4)
    }
}

struct SheWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SheWidget", provider: SheProvider()) { entry in
            SheWidgetView(entry: entry)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("佘")
        .description("看自己位置和电量")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SheActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var place: String
        var battery: Int
        var status: String
    }
}

struct SheLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SheActivityAttributes.self) { context in
            HStack(spacing: 10) {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                VStack(alignment: .leading, spacing: 2) {
                    Text("佘 · \(context.state.place)").font(.subheadline.bold()).lineLimit(1)
                    Text(context.state.status == "无" ? "位置共享中" : context.state.status)
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if context.state.battery >= 0 {
                    Text("\(context.state.battery)%").font(.headline.bold())
                }
            }
            .padding(14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "heart.fill")
                        .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.place).font(.subheadline.bold()).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.battery >= 0 {
                        Text("\(context.state.battery)%").font(.subheadline.bold())
                    }
                }
            } compactLeading: {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
            } compactTrailing: {
                Text(context.state.battery >= 0 ? "\(context.state.battery)%" : "佘")
                    .font(.caption.bold())
            } minimal: {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
            }
        }
    }
}

@main
struct SheWidgetBundle: WidgetBundle {
    var body: some Widget {
        SheWidget()
        SheLiveActivity()
    }
}
