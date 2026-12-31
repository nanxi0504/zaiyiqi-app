import SwiftUI
import MapKit
import CoreLocation
import CoreMotion
import Network

let pink = Color(red: 1.0, green: 0.36, blue: 0.54)
let mint = Color(red: 0.85, green: 0.96, blue: 0.88)

@main
struct ZaiYiQiApp: App {
    var body: some Scene { WindowGroup { RootView() } }
}

// MARK: - Device / location state (real device data where iOS allows)
final class DeviceState: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var battery: Int = 96
    @Published var charging = false
    @Published var network = "WiFi"
    @Published var steps = 0
    @Published var speedKmh = 0
    private let manager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let monitor = NWPathMonitor()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBattery()
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.network = path.usesInterfaceType(.wifi) ? "WiFi" : "流量"
            }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
        if CMPedometer.isStepCountingAvailable() {
            let start = Calendar.current.startOfDay(for: Date())
            pedometer.queryPedometerData(from: start, to: Date()) { [weak self] data, _ in
                DispatchQueue.main.async { self?.steps = data?.numberOfSteps.intValue ?? 0 }
            }
        }
    }
    func requestLocation() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }
    func refreshBattery() {
        let level = UIDevice.current.batteryLevel
        if level >= 0 { battery = Int(level * 100) }
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        location = locs.last
        if let s = locs.last?.speed, s > 0 { speedKmh = Int(s * 3.6) } else { speedKmh = 0 }
    }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways {
            m.startUpdatingLocation()
        }
    }
}

struct Person: Identifiable {
    let id = UUID()
    let name: String
    let initial: String
    let color: Color
    let battery: Int
    let place: String
    let stay: String
    let distance: String
    let latOffset: Double
    let lonOffset: Double
    var pinned = false
}

let partner = Person(name: "甜酒", initial: "甜", color: pink, battery: 82, place: "公司", stay: "停留 2小时", distance: "1.2 公里", latOffset: 0.008, lonOffset: 0.006, pinned: true)
let friends = [
    Person(name: "阿杰", initial: "杰", color: Color(red: 0.2, green: 0.7, blue: 0.5), battery: 64, place: "健身房", stay: "停留 46分钟", distance: "3.8 公里", latOffset: -0.01, lonOffset: 0.014),
    Person(name: "小林", initial: "林", color: .gray, battery: 41, place: "位置已冻结", stay: "停留不显示", distance: "—", latOffset: 0.012, lonOffset: -0.012)
]

struct RootView: View {
    @StateObject var device = DeviceState()
    var body: some View {
        TabView {
            MapPage(device: device).tabItem { Label("地图", systemImage: "mappin.and.ellipse") }
            FeedPage().tabItem { Label("动态", systemImage: "clock") }
            ReportPage().tabItem { Label("报告", systemImage: "chart.bar") }
            ChatListPage().tabItem { Label("聊天", systemImage: "bubble.left.and.bubble.right") }
        }
        .tint(pink)
        .onAppear { device.requestLocation(); device.refreshBattery() }
    }
}

// MARK: - Map page (real MapKit map)
struct MapPage: View {
    @ObservedObject var device: DeviceState
    @State private var camera: MapCameraPosition = .automatic
    @State private var expanded = false
    @State private var visibility = "精准位置"
    @State private var showShareAlert = false
    @State private var callMode: String? = nil

    var center: CLLocationCoordinate2D {
        device.location?.coordinate ?? CLLocationCoordinate2D(latitude: 34.0522, longitude: -118.2437)
    }
    func coord(_ p: Person) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: center.latitude + p.latOffset, longitude: center.longitude + p.lonOffset)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Map(position: $camera) {
                    UserAnnotation()
                    Annotation(partner.name, coordinate: coord(partner)) { bubble(partner) }
                    ForEach(friends) { f in
                        Annotation(f.name, coordinate: coord(f)) { bubble(f) }
                    }
                }
                .mapStyle(.standard)
                .ignoresSafeArea(edges: .top)

                VStack(spacing: 0) {
                    header
                    Spacer()
                    sheet
                }
            }
            .navigationBarHidden(true)
            .alert("屏幕共享", isPresented: $showShareAlert) {
                Button("好", role: .cancel) {}
            } message: { Text("已发出请求，等她点同意。每次都要对方同意。") }
            .sheet(item: Binding(get: { callMode.map { CallItem(mode: $0) } }, set: { callMode = $0?.mode })) { item in
                CallView(name: partner.name, mode: item.mode)
            }
        }
    }

    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("佘").font(.headline.bold()).foregroundColor(pink)
                Text("我们相距").font(.subheadline).foregroundColor(.secondary)
                Text("1.2 公里").font(.system(size: 34, weight: .bold))
                Text("她在公司 · 停留 2 小时").font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            HStack(spacing: -6) {
                Image(systemName: "heart.fill").font(.system(size: 44)).foregroundColor(pink)
                Image(systemName: "heart.fill").font(.system(size: 34)).foregroundColor(Color(red: 0.45, green: 0.85, blue: 0.55))
                    .offset(y: 12)
            }
        }
        .padding(16)
        .background(LinearGradient(colors: [mint, Color.white.opacity(0.92)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }

    func bubble(_ p: Person) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(p.color).frame(width: 56, height: 56)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(radius: 6)
                Text(p.initial).font(.title3.bold()).foregroundColor(.white)
            }
            Text("\(p.name) \(p.battery)%")
                .font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                .background(.white).clipShape(Capsule()).shadow(radius: 3)
        }
    }

    var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(Color.gray.opacity(0.3)).frame(width: 48, height: 5)
                .frame(maxWidth: .infinity)
                .onTapGesture { withAnimation { expanded.toggle() } }
            HStack(spacing: 12) {
                avatar(partner, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(partner.name).font(.title3.bold())
                        Text("情侣 · 已绑定").font(.caption.bold()).foregroundColor(pink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(pink.opacity(0.12)).clipShape(Capsule()) }
                    Text("公司 · 1.2 公里").font(.subheadline).foregroundColor(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(partner.battery)%").font(.title2.bold()).foregroundColor(pink)
                    Text("电量 · 充电中").font(.caption).foregroundColor(.secondary)
                }
            }
            HStack(spacing: 10) {
                infoCard("网络", "WiFi")
                infoCard("她那边天气", "晴 24°")
                infoCard("车速", "\(device.speedKmh) km/h")
            }
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            infoCard("开手机时间", "今天 09:12")
                            infoCard("纪念日", "第 128 天")
                            infoCard("步数", "\(device.steps) 步")
                            infoCard("睡眠", "7 小时 20 分")
                            infoCard("到家离家", "08:40 离家")
                            infoCard("一起听歌", "《我很快乐》")
                            infoCard("我的电量", "\(device.battery)%\(device.charging ? " 充电中" : "")")
                            infoCard("我的网络", device.network)
                        }
                        Text("去过哪 · 轨迹").font(.headline)
                        Text("家 → 公司 → 奶茶店 → 公司").foregroundColor(.secondary)
                        HStack(spacing: 10) {
                            bigButton("语音通话", "phone.fill") { callMode = "语音" }
                            bigButton("视频通话", "video.fill") { callMode = "视频" }
                        }
                        bigButton("屏幕共享", "rectangle.on.rectangle") { showShareAlert = true }

                        Divider()
                        Text("好友").font(.headline)
                        ForEach(friends) { f in
                            HStack(spacing: 12) {
                                avatar(f, size: 48)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.name).font(.headline)
                                    Text("\(f.place) · \(f.stay) · \(f.distance)").font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Text("\(f.battery)%").font(.headline)
                            }
                        }
                        Text("我的位置对好友").font(.subheadline.bold())
                        Picker("隐身", selection: $visibility) {
                            Text("精准位置").tag("精准位置")
                            Text("模糊位置").tag("模糊位置")
                            Text("冻结位置").tag("冻结位置")
                        }.pickerStyle(.segmented)
                        bigButton("＋ 加好友", "person.badge.plus") {}
                    }
                }
                .frame(maxHeight: 380)
            }
        }
        .padding(18)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.1), radius: 16, y: -4)
        .onTapGesture { if !expanded { withAnimation { expanded = true } } }
    }

    func avatar(_ p: Person, size: CGFloat) -> some View {
        ZStack {
            Circle().fill(p.color.opacity(0.85)).frame(width: size, height: size)
            Text(p.initial).font(.title3.bold()).foregroundColor(.white)
        }
    }
    func infoCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.subheadline.bold()).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).background(pink.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 16))
    }
    func bigButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(pink).foregroundColor(.white).clipShape(Capsule())
        }
    }
}

struct CallItem: Identifiable { let mode: String; var id: String { mode } }

struct CallView: View {
    let name: String
    let mode: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        ZStack {
            LinearGradient(colors: [mint, Color(red: 1, green: 0.92, blue: 0.95)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    Circle().fill(pink.opacity(0.85)).frame(width: 120, height: 120)
                    Text(String(name.prefix(1))).font(.system(size: 48, weight: .bold)).foregroundColor(.white)
                }
                Text(name).font(.title.bold())
                Text(mode == "视频" ? "视频通话呼叫中…" : "语音通话呼叫中…").foregroundColor(.secondary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "phone.down.fill").font(.title2)
                        .frame(width: 72, height: 72).background(.red).foregroundColor(.white).clipShape(Circle())
                }
                Spacer().frame(height: 40)
            }
        }
    }
}

// MARK: - Date strip + feed + report
struct DateStrip: View {
    @Binding var selected: String
    let days = ["13", "14", "15", "16", "17", "今天"]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(days, id: \.self) { d in
                Button(d) { selected = d }
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(selected == d ? Color(red: 0.75, green: 0.92, blue: 0.45) : Color.gray.opacity(0.1))
                    .foregroundColor(.primary).clipShape(Capsule())
            }
        }
    }
}

struct FeedPage: View {
    @State private var day = "今天"
    var items: [(String, String, String, String)] {
        day == "今天" ? [
            ("lock.open.fill", "解锁了手机", "在公司", "14:52"),
            ("battery.100.bolt", "开始充电", "电量 82%", "14:30"),
            ("mappin.and.ellipse", "到达了公司", "停留 2 小时", "09:05"),
            ("house.fill", "离开了家", "到家离家提醒", "08:40"),
            ("moon.fill", "昨晚睡了", "睡眠 7 小时 20 分", "07:10")
        ] : [
            ("lock.open.fill", "解锁了手机", "在家", "21:14"),
            ("house.fill", "回到了家", "到家提醒", "20:02"),
            ("battery.25", "电量低", "电量 18%", "18:44")
        ]
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DateStrip(selected: $day)
                    ForEach(items, id: \.3) { it in
                        HStack(spacing: 14) {
                            Image(systemName: it.0).font(.title3).foregroundColor(pink)
                                .frame(width: 52, height: 52).background(pink.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(it.1).font(.headline)
                                Text(it.2).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(it.3).font(.caption).foregroundColor(.secondary)
                        }
                        .padding(14).background(.white).clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                }.padding(16)
            }
            .background(Color(red: 0.99, green: 0.96, blue: 0.97))
            .navigationTitle("动态")
        }
    }
}

struct ReportPage: View {
    @State private var day = "今天"
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DateStrip(selected: $day)
                    card("屏幕时长", day == "今天" ? "5 小时 36 分" : "4 小时 12 分", 0.62)
                    card("解锁次数", day == "今天" ? "48 次" : "39 次", 0.48)
                    Text("锁屏 / 解锁").font(.headline)
                    row("14:52 解锁", "当前正在使用手机")
                    row("14:20 锁屏", "用了 32 分钟")
                    row("13:48 解锁", "在公司")
                    Text("敏感记录").font(.headline)
                    row("关定位", "今天 0 次")
                    Text("桌面小组件").font(.headline)
                    HStack(spacing: 14) {
                        ZStack { Circle().fill(pink.opacity(0.85)).frame(width: 64, height: 64)
                            Text("甜").font(.title2.bold()).foregroundColor(.white) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("甜酒 · 1.2 公里").font(.headline)
                            Text("电量 82% · 公司 · 晴 24°").font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 1, green: 0.9, blue: 0.93)).clipShape(RoundedRectangle(cornerRadius: 24))
                }.padding(16)
            }
            .background(Color(red: 0.99, green: 0.96, blue: 0.97))
            .navigationTitle("手机报告")
        }
    }
    func card(_ t: String, _ v: String, _ p: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.caption).foregroundColor(.secondary)
            Text(v).font(.system(size: 32, weight: .bold)).foregroundColor(pink)
            ProgressView(value: p).tint(pink)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white).clipShape(RoundedRectangle(cornerRadius: 24))
    }
    func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a).font(.subheadline.bold()); Spacer(); Text(b).font(.caption).foregroundColor(.secondary) }
            .padding(14).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Chat list (couple pinned) + chat
struct ChatListPage: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { ChatView(person: partner) } label: { chatRow(partner, "你到哪啦", "14:52", pinned: true) }
                } header: { Text("置顶") }
                Section {
                    ForEach(friends) { f in
                        NavigationLink { ChatView(person: f) } label: { chatRow(f, "在吗", "13:20", pinned: false) }
                    }
                } header: { Text("好友") }
            }
            .navigationTitle("聊天")
        }
    }
    func chatRow(_ p: Person, _ last: String, _ time: String, pinned: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack { Circle().fill(p.color.opacity(0.85)).frame(width: 52, height: 52)
                Text(p.initial).font(.headline).foregroundColor(.white) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name).font(.headline)
                    if pinned {
                        Text("情侣").font(.caption2.bold()).foregroundColor(pink)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(pink.opacity(0.12)).clipShape(Capsule())
                    }
                }
                Text(last).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Text(time).font(.caption).foregroundColor(.secondary)
        }.padding(.vertical, 4)
    }
}

struct Msg: Identifiable { let id = UUID(); let text: String; let mine: Bool }

struct ChatView: View {
    let person: Person
    @State private var msgs = [Msg(text: "你到哪啦", mine: false), Msg(text: "快到了", mine: true)]
    @State private var input = ""
    @State private var callMode: String? = nil
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { callMode = "语音" } label: { Label("语音通话", systemImage: "phone.fill") }
                    .buttonStyle(.borderedProminent).tint(pink).clipShape(Capsule())
                Button { callMode = "视频" } label: { Label("视频通话", systemImage: "video.fill") }
                    .buttonStyle(.bordered).tint(pink).clipShape(Capsule())
                Spacer()
            }.padding(.horizontal, 16).padding(.vertical, 10)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(msgs) { m in
                        HStack {
                            if m.mine { Spacer() }
                            Text(m.text)
                                .padding(.horizontal, 16).padding(.vertical, 11)
                                .background(m.mine ? pink : Color.white)
                                .foregroundColor(m.mine ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                            if !m.mine { Spacer() }
                        }
                    }
                }.padding(16)
            }
            HStack(spacing: 8) {
                Button { send("❤️") } label: { Image(systemName: "heart.fill").foregroundColor(pink).font(.title3) }
                TextField("发消息…", text: $input)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.gray.opacity(0.1)).clipShape(Capsule())
                    .onSubmit { sendInput() }
                Button("发送") { sendInput() }
                    .font(.headline).padding(.horizontal, 18).padding(.vertical, 12)
                    .background(pink).foregroundColor(.white).clipShape(Capsule())
            }.padding(12)
        }
        .background(Color(red: 1, green: 0.96, blue: 0.97))
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { callMode.map { CallItem(mode: $0) } }, set: { callMode = $0?.mode })) { item in
            CallView(name: person.name, mode: item.mode)
        }
    }
    func sendInput() {
        let t = input.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        input = ""; send(t)
    }
    func send(_ t: String) {
        msgs.append(Msg(text: t, mine: true))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { msgs.append(Msg(text: "好呀", mine: false)) }
    }
}
