import WidgetKit
import SwiftUI
import ActivityKit

struct SheActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var place: String
        var battery: Int
        var status: String
    }
}

struct SheEntry: TimelineEntry {
    var date: Date
    var place: String
    var battery: Int
    var status: String
    var partnerLine: String
}

struct SheProvider: TimelineProvider {
    func placeholder(in context: Context) -> SheEntry {
        SheEntry(date: Date(), place: "佘", battery: -1, status: "", partnerLine: "")
    }
    func getSnapshot(in context: Context, completion: @escaping (SheEntry) -> Void) {
        completion(read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SheEntry>) -> Void) {
        let entry = read()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date())!
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
    func read() -> SheEntry {
        let d = UserDefaults(suiteName: "group.com.nanxi.zaiyiqi")
        return SheEntry(
            date: Date(),
            place: d?.string(forKey: "widgetPlace") ?? "打开佘更新",
            battery: d?.integer(forKey: "widgetBattery") ?? -1,
            status: d?.string(forKey: "widgetStatus") ?? "",
            partnerLine: d?.string(forKey: "widgetPartner") ?? "")
    }
}

struct SheWidgetView: View {
    var entry: SheEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                Text("佘").font(.headline.bold())
                Spacer()
                if entry.battery >= 0 {
                    Text("\(entry.battery)%").font(.headline.bold())
                        .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                }
            }
            Text(entry.place).font(.subheadline).lineLimit(2)
            if !entry.partnerLine.isEmpty {
                Text(entry.partnerLine).font(.caption).foregroundColor(.secondary).lineLimit(2)
            }
            if !entry.status.isEmpty && entry.status != "无" {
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
            if #available(iOS 17.0, *) {
                SheWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
            } else {
                SheWidgetView(entry: entry)
            }
        }
        .configurationDisplayName("佘")
        .description("看自己和对方的位置电量")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SheLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SheActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.place).font(.headline).lineLimit(1)
                    if !context.state.status.isEmpty && context.state.status != "无" {
                        Text(context.state.status).font(.caption).foregroundColor(.secondary)
                    }
                }
                Spacer()
                if context.state.battery >= 0 {
                    Text("\(context.state.battery)%").font(.title3.bold())
                        .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                }
            }
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "heart.fill")
                        .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.place).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.battery >= 0 {
                        Text("\(context.state.battery)%").bold()
                    }
                }
            } compactLeading: {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.36, blue: 0.54))
            } compactTrailing: {
                if context.state.battery >= 0 {
                    Text("\(context.state.battery)%")
                }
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
