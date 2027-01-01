import SwiftUI
import MapKit
import CoreLocation
import CoreMotion
import HealthKit
import Network
import UIKit
import AVFoundation
import UserNotifications
import ActivityKit
import WidgetKit
import PhotosUI
import Speech
import AVKit
import AudioToolbox

let pink = Color(red: 1.0, green: 0.36, blue: 0.54)
let mint = Color(red: 0.85, green: 0.96, blue: 0.88)
let pageBg = Color(red: 0.99, green: 0.96, blue: 0.97)

@main
struct ZaiYiQiApp: App {
    var body: some Scene { WindowGroup { RootView() } }
}

// MARK: - Own real device state. No partner/friend data exists until binding is built.
struct OwnEvent: Identifiable, Codable {
    var id = UUID()
    var date: Date
    var icon: String
    var title: String
    var detail: String
}

struct FriendItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var code: String
}

struct TrackPoint: Codable {
    var lat: Double
    var lon: Double
    var date: Date
}

final class DeviceState: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var headingDegrees: Double? = nil  // compass heading for AR find
    @Published var placeName: String = "定位中"
    @Published var authStatus: CLAuthorizationStatus = .notDetermined
    @Published var battery: Int? = nil          // nil = unknown, never guessed
    @Published var charging = false
    @Published var network = "检测中"
    @Published var stepsToday: Int? = nil
    @Published var speedKmh = 0
    @Published var isDriving = false            // only true in a car / sustained fast speed
    @Published var weatherText: String? = nil   // real weather at own location (Open-Meteo)
    @Published var sleepText: String? = nil     // real HealthKit sleep, nil = no data / not authorized
    @Published var unlockCounts: [String: Int] = [:]  // counted on this phone only, while app is alive
    @Published var accuracyMeters: Int? = nil   // real GPS accuracy, shown honestly
    @Published var lastLocationAt: Date? = nil
    @Published var preciseLocation = true
    @Published var trackPoints: [TrackPoint] = []
    @Published var myStatus: String = "无"
    @Published var nearbyAlertOn = false
    @Published var etaOn = false
    @Published var events: [OwnEvent] = []
    @Published var homeCoordinate: CLLocationCoordinate2D? = nil
    @Published var anniversary: Date? = nil
    let openedAt = Date()
    @Published var friends: [FriendItem] = []
    // Backend account + real partner/friend data (nil/empty until server says so)
    @Published var account: ServerUser? = nil
    @Published var partner: PartnerInfo? = nil
    @Published var incomingCall: IncomingCall? = nil
    @Published var updateURL: String? = nil
    func checkUpdate() {
        struct V: Decodable { var build: Int; var url: String }
        Task {
            if let v: V = try? await api("/api/version") {
                let mine = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
                await MainActor.run { self.updateURL = v.build > mine ? v.url : nil }
            }
        }
    }
    @Published var avatarConfig: AvatarConfig = AvatarConfig.from(
        json: UserDefaults.standard.string(forKey: "avatarConfig")) ?? AvatarConfig()
    func saveAvatar(_ c: AvatarConfig) {
        avatarConfig = c
        UserDefaults.standard.set(c.json, forKey: "avatarConfig")
        uploadPresence(force: true)
    }
    @Published var partnerTimeZone: TimeZone? = nil
    private var partnerTZKey = ""
    @Published var serverFriends: [FriendInfo] = []
    @Published var couplePending: [CouplePending] = []
    @Published var partnerEvents: [OwnEvent] = []
    @Published var groups: [GroupInfo] = []
    @Published var arrivalAlertOn = true
    @Published var lowBatteryAlertOn = true
    @Published var burnOn = false
    @Published var burnSeconds = 10
    @Published var appBackground: UIImage? = nil
    @Published var chatBackground: UIImage? = nil
    @Published var notifySound: String = "默认"
    func playNotifySound() {
        let ids: [String: SystemSoundID] = [
            "默认": 1007, "清脆": 1057, "柔和": 1003, "叮咚": 1013, "警报": 1005,
        ]
        if let id = ids[notifySound] { AudioServicesPlaySystemSound(id) }
    }
    var deviceModelText: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(validatingUTF8: $0) }
        } ?? ""
        let names = ["iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
                     "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
                     "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
                     "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
                     "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
                     "iPhone17,5": "iPhone 16e", "iPhone18,1": "iPhone 17 Pro",
                     "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17",
                     "iPhone18,4": "iPhone Air"]
        return names[machine] ?? (machine.isEmpty ? UIDevice.current.model : machine)
    }
    var storageFreeText: String {
        let attrs = try? FileManager.default.attributesOfFileSystem(
            forPath: NSHomeDirectory())
        guard let free = attrs?[.systemFreeSize] as? NSNumber else { return "暂无" }
        let gb = Double(free.int64Value) / 1_000_000_000
        return String(format: "剩余 %.1f GB", gb)
    }
    func backgroundURL(_ kind: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(kind + "-background.jpg")
    }
    func loadBackgrounds() {
        if let data = try? Data(contentsOf: backgroundURL("app")) {
            appBackground = UIImage(data: data)
        }
        if let data = try? Data(contentsOf: backgroundURL("chat")) {
            chatBackground = UIImage(data: data)
        }
    }
    func setBackground(_ kind: String, data: Data?) {
        if let data = data, let image = UIImage(data: data),
           let jpeg = image.jpegData(compressionQuality: 0.8) {
            try? jpeg.write(to: backgroundURL(kind))
            if kind == "app" { appBackground = image } else { chatBackground = image }
        } else {
            try? FileManager.default.removeItem(at: backgroundURL(kind))
            if kind == "app" { appBackground = nil } else { chatBackground = nil }
        }
    }
    @Published var companyCoordinate: CLLocationCoordinate2D? = nil
    @Published var schoolCoordinate: CLLocationCoordinate2D? = nil
    private var prevPartnerAtPlace: [String: Bool] = [:]
    private var prevPartnerLowBattery = false
    @Published var visibility: String = "精准位置"
    var isBound: Bool { partner != nil }
    var coupleDays: Int {
        if let a = anniversary {
            return max(1, (Calendar.current.dateComponents([.day],
                from: Calendar.current.startOfDay(for: a),
                to: Calendar.current.startOfDay(for: Date())).day ?? 0) + 1)
        }
        if let start = UserDefaults.standard.object(forKey: "boundSince") as? Date {
            return max(1, (Calendar.current.dateComponents([.day],
                from: Calendar.current.startOfDay(for: start),
                to: Calendar.current.startOfDay(for: Date())).day ?? 0) + 1)
        }
        return 1
    }
    var coupleLevel: Int {
        switch coupleDays {
        case ..<7: return 1
        case ..<30: return 2
        case ..<100: return 3
        case ..<200: return 4
        case ..<365: return 5
        case ..<730: return 6
        default: return 7
        }
    }
    var coupleLevelTitle: String {
        ["", "初遇", "心动", "热恋", "默契", "长情", "相守", "白头"][coupleLevel]
    }
    var coupleFrameColors: [Color] {
        switch coupleLevel {
        case 1: return [Color.gray.opacity(0.5), Color.gray.opacity(0.5)]
        case 2: return [pink.opacity(0.7), pink.opacity(0.7)]
        case 3: return [pink, Color(red: 0.45, green: 0.85, blue: 0.55)]
        case 4: return [Color.orange, pink]
        case 5: return [Color.purple, pink]
        case 6: return [Color(red: 0.85, green: 0.65, blue: 0.2), Color.orange]
        default: return [Color(red: 1, green: 0.84, blue: 0), Color(red: 0.85, green: 0.65, blue: 0.2)]
        }
    }
    private var token: String? = nil
    private var lastPresenceUpload: Date? = nil
    private var syncTimer: Timer? = nil
    static let apiBase = "https://she-backend.nanxi040504.workers.dev"

    private let manager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let activityManager = CMMotionActivityManager()
    private let monitor = NWPathMonitor()
    private let healthStore = HKHealthStore()
    private var automotive = false
    private var sustainedFast = false
    private var fastSince: Date? = nil
    private var lastGeocoded: CLLocation? = nil
    private var lastWeatherFetch: Date? = nil
    private var lastPlace: String? = nil

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .otherNavigation
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = false
        manager.headingFilter = 1
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        preciseLocation = manager.accuracyAuthorization == .fullAccuracy
        authStatus = manager.authorizationStatus
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBattery()
        NotificationCenter.default.addObserver(self, selector: #selector(batteryChanged),
            name: UIDevice.batteryStateDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(batteryChanged),
            name: UIDevice.batteryLevelDidChangeNotification, object: nil)
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                if path.status != .satisfied { self?.network = "无网络" }
                else if path.usesInterfaceType(.wifi) { self?.network = "WiFi" }
                else if path.usesInterfaceType(.cellular) { self?.network = "流量" }
                else { self?.network = "已连接" }
            }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
        NotificationCenter.default.addObserver(self, selector: #selector(deviceUnlocked),
            name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(deviceLocked),
            name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        startLockStateWatch()
        loadStored()
        addEvent(icon: "app.badge", title: "打开了佘", detail: "本机记录")
        requestSleep()
        startPedometer()
        startActivity()
        if token != nil { startSync() }
    }

    // MARK: stored own data
    private func loadStored() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "ownEvents"),
           let decoded = try? JSONDecoder().decode([OwnEvent].self, from: data) {
            events = decoded.filter { $0.date > Date().addingTimeInterval(-30 * 86400) }
        }
        if d.object(forKey: "homeLat") != nil {
            homeCoordinate = CLLocationCoordinate2D(latitude: d.double(forKey: "homeLat"),
                                                    longitude: d.double(forKey: "homeLon"))
        }
        if let t = d.object(forKey: "anniversary") as? Date { anniversary = t }
        unlockCounts = d.dictionary(forKey: "unlockCounts") as? [String: Int] ?? [:]
        myStatus = d.string(forKey: "myStatus") ?? "无"
        nearbyAlertOn = d.bool(forKey: "nearbyAlertOn")
        etaOn = d.bool(forKey: "etaOn")
        if let data = d.data(forKey: "trackPoints"),
           let decoded = try? JSONDecoder().decode([TrackPoint].self, from: data) {
            trackPoints = decoded.filter { $0.date > Date().addingTimeInterval(-30 * 86400) }
        }
        if let data = d.data(forKey: "friends"),
           let decoded = try? JSONDecoder().decode([FriendItem].self, from: data) {
            friends = decoded
        }
        visibility = d.string(forKey: "visibility") ?? "精准位置"
        arrivalAlertOn = d.object(forKey: "arrivalAlertOn") as? Bool ?? true
        lowBatteryAlertOn = d.object(forKey: "lowBatteryAlertOn") as? Bool ?? true
        burnOn = d.bool(forKey: "burnOn")
        burnSeconds = d.object(forKey: "burnSeconds") as? Int ?? 10
        notifySound = d.string(forKey: "notifySound") ?? "默认"
        loadBackgrounds()
        if d.object(forKey: "companyLat") != nil {
            companyCoordinate = CLLocationCoordinate2D(latitude: d.double(forKey: "companyLat"),
                                                       longitude: d.double(forKey: "companyLon"))
        }
        if d.object(forKey: "schoolLat") != nil {
            schoolCoordinate = CLLocationCoordinate2D(latitude: d.double(forKey: "schoolLat"),
                                                      longitude: d.double(forKey: "schoolLon"))
        }
        token = d.string(forKey: "apiToken")
        if let data = d.data(forKey: "account"),
           let decoded = try? JSONDecoder().decode(ServerUser.self, from: data) {
            account = decoded
        }
        if d.object(forKey: "unlockRecordStart") == nil {
            d.set(Date(), forKey: "unlockRecordStart")
        }
    }
    private func saveEvents() {
        if let data = try? JSONEncoder().encode(events) {
            UserDefaults.standard.set(data, forKey: "ownEvents")
        }
    }
    func addEvent(icon: String, title: String, detail: String) {
        DispatchQueue.main.async {
            self.events.insert(OwnEvent(date: Date(), icon: icon, title: title, detail: detail), at: 0)
            self.saveEvents()
        }
        uploadEvent(icon: icon, title: title, detail: detail)
    }
    func addFriend(name: String, code: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        friends.append(FriendItem(name: n, code: code.trimmingCharacters(in: .whitespaces)))
        if let data = try? JSONEncoder().encode(friends) {
            UserDefaults.standard.set(data, forKey: "friends")
        }
    }
    func setHomeHere() {
        guard let c = location?.coordinate else { return }
        homeCoordinate = c
        UserDefaults.standard.set(c.latitude, forKey: "homeLat")
        UserDefaults.standard.set(c.longitude, forKey: "homeLon")
        addEvent(icon: "house.fill", title: "设置了家的位置", detail: placeName)
        uploadPresence(force: true)
    }
    func clearHome() {
        homeCoordinate = nil
        UserDefaults.standard.removeObject(forKey: "homeLat")
        UserDefaults.standard.removeObject(forKey: "homeLon")
        addEvent(icon: "house.slash", title: "取消了家的位置", detail: "本机记录")
        uploadPresence(force: true)
    }
    // How long at current place: walk track points backwards while within 200m of now.
    var stayDurationText: String {
        guard let loc = location else { return "暂无" }
        var since = Date()
        for pt in trackPoints.reversed() {
            let d = loc.distance(from: CLLocation(latitude: pt.lat, longitude: pt.lon))
            if d <= 200 { since = pt.date } else { break }
        }
        let mins = Int(Date().timeIntervalSince(since) / 60)
        if mins < 1 { return "刚到" }
        if mins < 60 { return "呆了 \(mins) 分钟" }
        return "呆了 \(mins / 60) 小时 \(mins % 60) 分"
    }
    func setAnniversary(_ date: Date?) {
        anniversary = date
        if let date = date { UserDefaults.standard.set(date, forKey: "anniversary") }
        else { UserDefaults.standard.removeObject(forKey: "anniversary") }
    }
    var homeStatus: String {
        guard let home = homeCoordinate, let loc = location else { return "未设置家" }
        let dist = loc.distance(from: CLLocation(latitude: home.latitude, longitude: home.longitude))
        if dist <= 200 { return "在家" }
        return dist < 1000 ? "离家 \(Int(dist)) 米" : String(format: "离家 %.1f 公里", dist / 1000)
    }
    var anniversaryText: String {
        guard let a = anniversary else { return "未设置" }
        let days = Calendar.current.dateComponents([.day],
            from: Calendar.current.startOfDay(for: a),
            to: Calendar.current.startOfDay(for: Date())).day ?? 0
        return "第 \(days + 1) 天"
    }
    // MARK: unlock counting (this phone only; missed while app is killed)
    private func dayKey(_ day: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }
    // Lock/unlock recorded on this phone only, while the app is alive.
    // If the system kills the app, lock/unlock during that time cannot be
    // recorded and is never invented. Two signals feed one deduped path:
    // protected-data notifications + the springboard lockstate notify.
    private var lastLockState: Bool? = nil   // true = locked
    private var lastLockEventAt: Date? = nil
    private func startLockStateWatch() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        for name in ["com.apple.springboard.lockstate",
                     "com.apple.springboard.hasBlankedScreen"] {
            CFNotificationCenterAddObserver(center, observer, { _, observer, _, _, _ in
                guard let observer = observer else { return }
                let me = Unmanaged<DeviceState>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    me.lockStateChanged(locked: !UIApplication.shared.isProtectedDataAvailable)
                }
            }, name as CFString, nil, .deliverImmediately)
        }
    }
    private func lockStateChanged(locked: Bool) {
        if lastLockState == locked { return }
        if let last = lastLockEventAt, Date().timeIntervalSince(last) < 2,
           lastLockState != nil { return }
        lastLockState = locked
        lastLockEventAt = Date()
        uploadPresence(force: true)
        if locked {
            addEvent(icon: "lock.fill", title: "锁屏了", detail: "本机记录 · 关闭屏幕")
        } else {
            let key = dayKey(Date())
            unlockCounts[key, default: 0] += 1
            UserDefaults.standard.set(unlockCounts, forKey: "unlockCounts")
            addEvent(icon: "lock.open.fill", title: "解锁了手机", detail: "本机记录 · 打开屏幕")
        }
    }
    @objc private func deviceUnlocked() { lockStateChanged(locked: false) }
    @objc private func deviceLocked() { lockStateChanged(locked: true) }
    func unlockText(on day: Date) -> String {
        if let start = UserDefaults.standard.object(forKey: "unlockRecordStart") as? Date,
           Calendar.current.startOfDay(for: day) < Calendar.current.startOfDay(for: start) {
            return "暂无"
        }
        return "\(unlockCounts[dayKey(day)] ?? 0) 次"
    }

    // MARK: sleep from HealthKit (real data only)
    func requestSleep() {
        guard HKHealthStore.isHealthDataAvailable(),
              let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return }
        healthStore.requestAuthorization(toShare: nil, read: [sleepType]) { [weak self] _, _ in
            self?.loadSleep(on: Date()) { text in
                DispatchQueue.main.async { self?.sleepText = text }
            }
        }
    }
    func loadSleep(on day: Date, completion: @escaping (String?) -> Void) {
        guard HKHealthStore.isHealthDataAvailable(),
              let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            completion(nil); return
        }
        let cal = Calendar.current
        let start = cal.date(byAdding: .hour, value: -6, to: cal.startOfDay(for: day))!
        let end = min(Date(), cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: day))!)
        guard end > start else { completion(nil); return }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let query = HKSampleQuery(sampleType: sleepType, predicate: predicate,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
            var seconds: TimeInterval = 0
            for sample in (samples as? [HKCategorySample]) ?? [] {
                let v = HKCategoryValueSleepAnalysis(rawValue: sample.value)
                if v == .asleepCore || v == .asleepDeep || v == .asleepREM || v == .asleepUnspecified {
                    seconds += sample.endDate.timeIntervalSince(sample.startDate)
                }
            }
            guard seconds > 0 else { completion(nil); return }
            let mins = Int(seconds / 60)
            completion(mins >= 60 ? "\(mins / 60) 小时 \(mins % 60) 分" : "\(mins) 分")
        }
        healthStore.execute(query)
    }


    // Partner timezone from her coordinates (reverse geocode), cached.
    func loadPartnerTimeZone() {
        guard let pp = partner?.presence, let lat = pp.lat, let lon = pp.lon else { return }
        let key = String(format: "%.1f,%.1f", lat, lon)
        guard key != partnerTZKey else { return }
        partnerTZKey = key
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)) { [weak self] marks, _ in
            if let tz = marks?.first?.timeZone {
                DispatchQueue.main.async { self?.partnerTimeZone = tz }
            }
        }
    }
    var partnerTimeText: String {
        guard let tz = partnerTimeZone else { return "暂无" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = tz
        return f.string(from: Date())
    }
    // Sunrise/sunset (NOAA approximation) for a coordinate, in given timezone.
    func sunTimes(lat: Double, lon: Double, tz: TimeZone) -> (rise: String, set: String, isNight: Bool)? {
        let now = Date()
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let dayOfYear = Double(cal.ordinality(of: .day, in: .year, for: now) ?? 1)
        let lngHour = lon / 15.0
        func calc(isRise: Bool) -> Double? {
            let t = dayOfYear + ((isRise ? 6.0 : 18.0) - lngHour) / 24.0
            let m = (0.9856 * t) - 3.289
            var l = m + (1.916 * sin(m * .pi / 180)) + (0.020 * sin(2 * m * .pi / 180)) + 282.634
            while l < 0 { l += 360 }; while l >= 360 { l -= 360 }
            var ra = atan(0.91764 * tan(l * .pi / 180)) * 180 / .pi
            while ra < 0 { ra += 360 }; while ra >= 360 { ra -= 360 }
            ra += (floor(l / 90) * 90) - (floor(ra / 90) * 90)
            ra /= 15.0
            let sinDec = 0.39782 * sin(l * .pi / 180)
            let cosDec = cos(asin(sinDec))
            let cosH = (cos(90.833 * .pi / 180) - (sinDec * sin(lat * .pi / 180)))
                / (cosDec * cos(lat * .pi / 180))
            guard cosH >= -1, cosH <= 1 else { return nil }
            var h = isRise ? 360 - acos(cosH) * 180 / .pi : acos(cosH) * 180 / .pi
            h /= 15.0
            let localMean = h + ra - (0.06571 * t) - 6.622
            var ut = localMean - lngHour
            while ut < 0 { ut += 24 }; while ut >= 24 { ut -= 24 }
            return ut
        }
        guard let riseUT = calc(isRise: true), let setUT = calc(isRise: false) else { return nil }
        let offset = Double(tz.secondsFromGMT(for: now)) / 3600.0
        func fmt(_ ut: Double) -> String {
            var v = ut + offset
            while v < 0 { v += 24 }; while v >= 24 { v -= 24 }
            return String(format: "%02d:%02d", Int(v), Int((v - floor(v)) * 60))
        }
        let nowLocal = Double(cal.component(.hour, from: now))
            + Double(cal.component(.minute, from: now)) / 60.0
        var riseLocal = riseUT + offset; while riseLocal < 0 { riseLocal += 24 }; while riseLocal >= 24 { riseLocal -= 24 }
        var setLocal = setUT + offset; while setLocal < 0 { setLocal += 24 }; while setLocal >= 24 { setLocal -= 24 }
        return (fmt(riseUT), fmt(setUT), nowLocal < riseLocal || nowLocal >= setLocal)
    }
    var mySunText: String {
        guard let loc = location,
              let s = sunTimes(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                               tz: TimeZone.current) else { return "暂无" }
        return "日出\(s.rise) 日落\(s.set)"
    }
    var partnerSunText: String {
        guard let pp = partner?.presence, let lat = pp.lat, let lon = pp.lon,
              let tz = partnerTimeZone,
              let s = sunTimes(lat: lat, lon: lon, tz: tz) else { return "暂无" }
        return "日出\(s.rise) 日落\(s.set) · \(s.isNight ? "天黑了" : "天亮着")"
    }
    var isNightHere: Bool {
        if let loc = location,
           let s = sunTimes(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                            tz: TimeZone.current) { return s.isNight }
        let h = Calendar.current.component(.hour, from: Date())
        return h >= 19 || h < 6
    }
    var displayStatus: String { isDriving ? "开车中" : myStatus }
    func setStatus(_ status: String) {
        myStatus = status
        UserDefaults.standard.set(status, forKey: "myStatus")
        syncWidgetData()
        uploadPresence(force: true)
    }
    func setVisibility(_ v: String) {
        visibility = v
        UserDefaults.standard.set(v, forKey: "visibility")
        uploadPresence(force: true)
    }
    func setArrivalAlert(_ on: Bool) {
        arrivalAlertOn = on
        UserDefaults.standard.set(on, forKey: "arrivalAlertOn")
        if on { requestNotifications() }
    }
    func setLowBatteryAlert(_ on: Bool) {
        lowBatteryAlertOn = on
        UserDefaults.standard.set(on, forKey: "lowBatteryAlertOn")
        if on { requestNotifications() }
    }
    func requestNotifications() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }
    func notify(_ title: String, _ body: String) {
        playNotifySound()
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body
        content.sound = notifySound == "静音" ? nil : .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
    func setPlaceHere(_ kind: String) {
        guard let c = location?.coordinate else { return }
        if kind == "company" { companyCoordinate = c } else { schoolCoordinate = c }
        UserDefaults.standard.set(c.latitude, forKey: kind + "Lat")
        UserDefaults.standard.set(c.longitude, forKey: kind + "Lon")
        uploadPresence(force: true)
    }
    func clearPlace(_ kind: String) {
        if kind == "company" { companyCoordinate = nil } else { schoolCoordinate = nil }
        UserDefaults.standard.removeObject(forKey: kind + "Lat")
        UserDefaults.standard.removeObject(forKey: kind + "Lon")
        uploadPresence(force: true)
    }
    func syncWidgetData() {
        let d = UserDefaults(suiteName: "group.com.nanxi.zaiyiqi")
        d?.set(placeName, forKey: "widgetPlace")
        d?.set(battery ?? -1, forKey: "widgetBattery")
        d?.set(displayStatus, forKey: "widgetStatus")
        if let partner = partner {
            var line = "\(partner.name) · \(partnerScreenText)"
            if let dist = partnerDistanceText { line += " · \(dist)" }
            d?.set(line, forKey: "widgetPartner")
        } else {
            d?.removeObject(forKey: "widgetPartner")
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
    // Screen-on estimate from own lock/unlock records. iOS gives no real
    // screen time or other-app records; this is an estimate, labelled so.
    func screenEstimateText(events list: [OwnEvent], on day: Date) -> String {
        let dayEvents = list
            .filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
            .sorted { $0.date < $1.date }
        var seconds: TimeInterval = 0
        var unlockAt: Date? = nil
        var counted = false
        for e in dayEvents {
            if e.title.contains("解锁") { unlockAt = e.date }
            else if e.title.contains("锁屏"), let start = unlockAt {
                seconds += e.date.timeIntervalSince(start)
                unlockAt = nil; counted = true
            }
        }
        if let start = unlockAt, Calendar.current.isDateInToday(day) {
            seconds += Date().timeIntervalSince(start); counted = true
        }
        guard counted, seconds > 0 else { return "暂无" }
        let mins = Int(seconds / 60)
        return mins >= 60 ? "约 \(mins / 60) 小时 \(mins % 60) 分" : "约 \(mins) 分钟"
    }
    func openAppCount(events list: [OwnEvent], on day: Date) -> Int {
        list.filter { $0.title.contains("打开了佘")
            && Calendar.current.isDate($0.date, inSameDayAs: day) }.count
    }
    func setNearbyAlert(_ on: Bool) {
        nearbyAlertOn = on
        UserDefaults.standard.set(on, forKey: "nearbyAlertOn")
    }
    func setEta(_ on: Bool) {
        etaOn = on
        UserDefaults.standard.set(on, forKey: "etaOn")
    }
    var lastOnlineText: String {
        guard let t = lastLocationAt else { return "暂无" }
        return "\(placeName) · \(timeText(t))"
    }
    var todayTrack: [TrackPoint] {
        trackPoints.filter { Calendar.current.isDateInToday($0.date) }
    }
    var todayTrackDistanceText: String {
        let pts = todayTrack
        guard pts.count > 1 else { return "暂无" }
        var meters: Double = 0
        for i in 1..<pts.count {
            meters += CLLocation(latitude: pts[i].lat, longitude: pts[i].lon)
                .distance(from: CLLocation(latitude: pts[i-1].lat, longitude: pts[i-1].lon))
        }
        return meters < 1000 ? "\(Int(meters)) 米" : String(format: "%.1f 公里", meters / 1000)
    }

    // MARK: history track (own recorded locations, kept 30 days)
    func track(on day: Date) -> [TrackPoint] {
        trackPoints.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }
    func trackDistanceText(on day: Date) -> String {
        let pts = track(on: day)
        guard pts.count > 1 else { return "暂无" }
        var meters: Double = 0
        for i in 1..<pts.count {
            meters += CLLocation(latitude: pts[i].lat, longitude: pts[i].lon)
                .distance(from: CLLocation(latitude: pts[i-1].lat, longitude: pts[i-1].lon))
        }
        return meters < 1000 ? "\(Int(meters)) 米" : String(format: "%.1f 公里", meters / 1000)
    }
    func visitedPlaces(on day: Date) -> [String] {
        var seen: [String] = []
        for e in events.reversed()
        where e.title.hasPrefix("到达了") && Calendar.current.isDate(e.date, inSameDayAs: day) {
            let place = String(e.title.dropFirst(3))
            if seen.last != place { seen.append(place) }
        }
        return seen
    }
    var emergencyText: String {
        guard let loc = location else { return "我需要帮助，但佘还没定位到我的位置" }
        let lat = loc.coordinate.latitude, lon = loc.coordinate.longitude
        return "我需要帮助，我在\(placeName)。位置：https://maps.apple.com/?ll=\(lat),\(lon)"
    }
    private func recordTrack(_ loc: CLLocation) {
        if let last = trackPoints.last {
            let moved = loc.distance(from: CLLocation(latitude: last.lat, longitude: last.lon))
            if moved < 20 && Date().timeIntervalSince(last.date) < 60 { return }
        }
        trackPoints.append(TrackPoint(lat: loc.coordinate.latitude,
                                      lon: loc.coordinate.longitude, date: Date()))
        trackPoints = trackPoints.filter { $0.date > Date().addingTimeInterval(-30 * 86400) }
        if let data = try? JSONEncoder().encode(trackPoints) {
            UserDefaults.standard.set(data, forKey: "trackPoints")
        }
    }

    var visitedPlaces: [String] {
        var seen: [String] = []
        for e in events.reversed() where e.title.hasPrefix("到达了") {
            let p = String(e.title.dropFirst(3))
            if seen.last != p { seen.append(p) }
        }
        return seen
    }

    // MARK: sensors
    func requestLocation() {
        // Always: keep recording location and lock/unlock while backgrounded.
        manager.requestAlwaysAuthorization()
        manager.startUpdatingLocation()
    }
    @objc private func batteryChanged() {
        let wasCharging = charging
        refreshBattery()
        uploadPresence(force: true)
        if charging && !wasCharging {
            addEvent(icon: "battery.100.bolt", title: "开始充电",
                     detail: battery.map { "电量 \($0)%" } ?? "")
        } else if !charging && wasCharging {
            addEvent(icon: "battery.75", title: "充电结束",
                     detail: battery.map { "电量 \($0)%" } ?? "")
        }
    }
    func refreshBattery() {
        let level = UIDevice.current.batteryLevel
        battery = level >= 0 ? Int((level * 100).rounded()) : nil
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
    }
    private func startPedometer() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let start = Calendar.current.startOfDay(for: Date())
        pedometer.queryPedometerData(from: start, to: Date()) { [weak self] data, _ in
            DispatchQueue.main.async { self?.stepsToday = data?.numberOfSteps.intValue }
        }
        pedometer.startUpdates(from: start) { [weak self] data, _ in
            DispatchQueue.main.async { self?.stepsToday = data?.numberOfSteps.intValue }
        }
    }
    func steps(on day: Date, completion: @escaping (Int?) -> Void) {
        guard CMPedometer.isStepCountingAvailable() else { completion(nil); return }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = min(Date(), cal.date(byAdding: .day, value: 1, to: start) ?? Date())
        pedometer.queryPedometerData(from: start, to: end) { data, _ in
            DispatchQueue.main.async { completion(data?.numberOfSteps.intValue) }
        }
    }
    private func startActivity() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        activityManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let self = self, let activity = activity else { return }
            self.automotive = activity.automotive && activity.confidence != .low
            self.updateDriving()
        }
    }
    private func updateDriving() {
        let driving = automotive || sustainedFast
        if driving != isDriving { isDriving = driving }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        location = loc
        accuracyMeters = loc.horizontalAccuracy >= 0 ? Int(loc.horizontalAccuracy.rounded()) : nil
        lastLocationAt = loc.timestamp
        preciseLocation = m.accuracyAuthorization == .fullAccuracy
        recordTrack(loc)
        syncWidgetData()
        uploadPresence(force: false)
        speedKmh = loc.speed > 0 ? Int((loc.speed * 3.6).rounded()) : 0
        // Driving only when speed stays at car level, not a single GPS spike.
        if speedKmh > 15 {
            if fastSince == nil { fastSince = Date() }
            if let since = fastSince, Date().timeIntervalSince(since) >= 5 { sustainedFast = true }
        } else if speedKmh < 8 {
            sustainedFast = false
            fastSince = nil
        }
        updateDriving()
        fetchWeather(loc)
        if lastGeocoded == nil || loc.distance(from: lastGeocoded!) > 200 {
            lastGeocoded = loc
            reverseGeocode(loc)
        }
    }
    func locationManager(_ m: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let h = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        if h >= 0 { headingDegrees = h }
    }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        authStatus = m.authorizationStatus
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways {
            m.startUpdatingLocation()
        }
    }
    private func reverseGeocode(_ loc: CLLocation) {
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
            guard let self = self, let p = placemarks?.first else { return }
            let parts = [p.locality, p.thoroughfare].compactMap { $0 }
            let name = parts.isEmpty ? (p.subLocality ?? p.name ?? "当前位置") : parts.joined(separator: " · ")
            DispatchQueue.main.async {
                self.placeName = name
                if self.lastPlace != nil && self.lastPlace != name {
                    self.addEvent(icon: "mappin.and.ellipse", title: "到达了\(name)", detail: "本机定位")
                }
                self.lastPlace = name
            }
        }
    }
    private func fetchWeather(_ loc: CLLocation) {
        if let last = lastWeatherFetch, Date().timeIntervalSince(last) < 600 { return }
        lastWeatherFetch = Date()
        // US: NWS hourly forecast matches Apple Weather closely (rain shows as rain).
        // Elsewhere / on failure: Open-Meteo with precipitation check.
        var req = URLRequest(url: URL(string: "https://api.weather.gov/points/\(loc.coordinate.latitude),\(loc.coordinate.longitude)")!)
        req.setValue("SheApp/2.0 (weather)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            let hourly = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? [String: Any]
            let props = hourly?["properties"] as? [String: Any]
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let hourlyURL = props?["forecastHourly"] as? String,
                  let url = URL(string: hourlyURL) else { self.fetchWeatherFallback(loc); return }
            var r2 = URLRequest(url: url)
            r2.setValue("SheApp/2.0 (weather)", forHTTPHeaderField: "User-Agent")
            r2.setValue("application/geo+json", forHTTPHeaderField: "Accept")
            URLSession.shared.dataTask(with: r2) { [weak self] data2, resp2, _ in
                guard let self = self,
                      (resp2 as? HTTPURLResponse)?.statusCode == 200,
                      let json = (try? JSONSerialization.jsonObject(with: data2 ?? Data())) as? [String: Any],
                      let periods = (json["properties"] as? [String: Any])?["periods"] as? [[String: Any]],
                      let first = periods.first,
                      let tempF = first["temperature"] as? Double,
                      let short = first["shortForecast"] as? String else { self?.fetchWeatherFallback(loc); return }
                let low = short.lowercased()
                let desc: String
                if low.contains("thunder") { desc = "雷雨" }
                else if low.contains("snow") || low.contains("sleet") || low.contains("ice") { desc = "雪" }
                else if low.contains("rain") || low.contains("shower") || low.contains("drizzle") { desc = "雨" }
                else if low.contains("fog") { desc = "雾" }
                else if low.contains("sunny") || low.contains("clear") { desc = "晴" }
                else if low.contains("cloud") || low.contains("overcast") { desc = low.contains("mostly") || low.contains("partly") ? "多云" : "阴" }
                else { desc = "多云" }
                let tempC = (tempF - 32) * 5 / 9
                DispatchQueue.main.async { self.weatherText = "\(desc) \(Int(tempC.rounded()))°" }
            }.resume()
        }.resume()
    }
    private func fetchWeatherFallback(_ loc: CLLocation) {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(loc.coordinate.latitude)&longitude=\(loc.coordinate.longitude)&current=temperature_2m,weather_code,precipitation,rain,showers&timezone=auto")!
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let temp = current["temperature_2m"] as? Double,
                  let code = current["weather_code"] as? Int else { return }
            let precip = (current["precipitation"] as? Double) ?? 0
            let rain = (current["rain"] as? Double) ?? 0
            let showers = (current["showers"] as? Double) ?? 0
            let desc: String
            if precip > 0 || rain > 0 || showers > 0 { desc = "雨" }
            else {
                switch code {
                case 0: desc = "晴"
                case 1, 2: desc = "多云"
                case 3: desc = "阴"
                case 45, 48: desc = "雾"
                case 51...67, 80...82: desc = "雨"
                case 71...77, 85, 86: desc = "雪"
                case 95...99: desc = "雷雨"
                default: desc = "多云"
                }
            }
            DispatchQueue.main.async { self?.weatherText = "\(desc) \(Int(temp.rounded()))°" }
        }.resume()
    }
}


// MARK: - Backend API (she-backend Worker + D1). Real data only.
struct ServerUser: Codable, Identifiable { var id: Int; var name: String; var code: String }
struct PresenceInfo: Codable {
    var lat: Double?; var lon: Double?; var place: String?; var battery: Int?
    var charging: Bool?; var network: String?; var steps: Int?
    var locked: Bool?; var lastUnlockAt: Double?; var lastLockAt: Double?
    var status: String?; var updatedAt: Double?; var homeLat: Double?; var homeLon: Double?
    var companyLat: Double?; var companyLon: Double?; var schoolLat: Double?; var schoolLon: Double?
    var deviceModel: String?; var systemVersion: String?; var storageFree: String?; var avatar: String?
}
struct FriendInfo: Codable, Identifiable {
    var id: Int; var name: String; var code: String
    var status: String; var incoming: Bool; var presence: PresenceInfo?
}
struct PartnerInfo: Codable { var id: Int; var name: String; var code: String; var presence: PresenceInfo? }
struct CouplePending: Codable, Identifiable { var id: Int; var name: String; var code: String; var incoming: Bool }
struct MeResponse: Codable {
    var me: ServerUser; var partner: PartnerInfo?
    var friends: [FriendInfo]; var couplePending: [CouplePending]
    var groups: [GroupInfo]?
    var ring: RingInfo?
    var call: IncomingCall?
}
struct RingInfo: Codable { var fromId: Int; var fromName: String; var at: Double }
struct AuthResponse: Codable { var token: String; var id: Int; var name: String; var code: String }
struct ChatMessage: Codable, Identifiable { var id: Int; var fromId: Int; var toId: Int; var text: String; var at: Double; var kind: String?; var seconds: Int?; var audio: String?; var readAt: Double?; var recalled: Bool?; var transcript: String?; var burnSeconds: Int? }
struct MessagesResponse: Codable { var messages: [ChatMessage] }
struct PartnerEventDTO: Codable { var icon: String; var title: String; var detail: String; var at: Double }
struct PartnerEventsResponse: Codable { var events: [PartnerEventDTO] }
struct OkResponse: Codable { var ok: Bool?; var status: String?; var id: Int? }
struct GroupMember: Codable, Identifiable { var id: Int; var name: String }
struct GroupInfo: Codable, Identifiable { var id: Int; var name: String; var members: [GroupMember] }
struct GroupMessage: Codable, Identifiable { var id: Int; var fromId: Int; var fromName: String; var text: String; var at: Double; var kind: String?; var seconds: Int?; var audio: String?; var readAt: Double?; var recalled: Bool?; var transcript: String?; var burnSeconds: Int? }
struct GroupMessagesResponse: Codable { var messages: [GroupMessage] }
struct DistancePoint: Codable, Identifiable { var at: Double; var meters: Int; var id: Double { at } }
struct DistanceHistoryResponse: Codable { var points: [DistancePoint] }
struct CommonFriendsResponse: Codable { var common: [ServerUser] }
struct WatchState: Codable { var url: String?; var playing: Bool; var position: Double; var updatedBy: Int?; var updatedAt: Double? }
struct WatchResponse: Codable { var watch: WatchState? }
struct ApiErrorDTO: Codable { var error: String? }

extension DeviceState {
    func api<T: Decodable>(_ path: String, method: String = "GET",
                           body: [String: Any]? = nil) async throws -> T {
        var req = URLRequest(url: URL(string: DeviceState.apiBase + path)!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let token = token { req.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        if let body = body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 {
            let msg = (try? JSONDecoder().decode(ApiErrorDTO.self, from: data))?.error ?? "服务器出错"
            throw NSError(domain: "she", code: status,
                          userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func saveAuth(_ r: AuthResponse) {
        token = r.token
        account = ServerUser(id: r.id, name: r.name, code: r.code)
        UserDefaults.standard.set(r.token, forKey: "apiToken")
        if let data = try? JSONEncoder().encode(account) {
            UserDefaults.standard.set(data, forKey: "account")
        }
        startSync()
        uploadPresence(force: true)
    }
    func register(name: String, password: String) async -> String? {
        do {
            let r: AuthResponse = try await api("/api/register", method: "POST",
                body: ["name": name, "password": password])
            await MainActor.run { saveAuth(r) }
            return nil
        } catch { return error.localizedDescription }
    }
    func login(code: String, password: String) async -> String? {
        do {
            let r: AuthResponse = try await api("/api/login", method: "POST",
                body: ["code": code, "password": password])
            await MainActor.run { saveAuth(r) }
            return nil
        } catch { return error.localizedDescription }
    }
    func logout() {
        token = nil; account = nil; partner = nil
        serverFriends = []; couplePending = []; partnerEvents = []
        UserDefaults.standard.removeObject(forKey: "apiToken")
        UserDefaults.standard.removeObject(forKey: "account")
        syncTimer?.invalidate(); syncTimer = nil
    }

    func startSync() {
        syncTimer?.invalidate()
        Task { await refreshMe() }
        syncTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { await self.refreshMe() }
            self.uploadPresence(force: false)
        }
    }
    func refreshMe() async {
        guard token != nil else { return }
        do {
            let r: MeResponse = try await api("/api/me")
            let ev: PartnerEventsResponse? = r.partner == nil ? nil
                : try? await api("/api/partner/events")
            await MainActor.run {
                self.account = r.me
                self.partner = r.partner
                if r.partner != nil,
                   UserDefaults.standard.object(forKey: "boundSince") == nil {
                    UserDefaults.standard.set(Date(), forKey: "boundSince")
                }
                self.serverFriends = r.friends
                self.couplePending = r.couplePending
                self.groups = r.groups ?? []
                self.handleRing(r.ring)
                if let c = r.call, c.at != self.incomingCall?.at { self.incomingCall = c }
                self.checkPartnerAlerts()
                self.syncWidgetData()
                self.loadPartnerTimeZone()
                if let ev = ev {
                    self.partnerEvents = ev.events.map {
                        OwnEvent(date: Date(timeIntervalSince1970: $0.at / 1000),
                                 icon: $0.icon, title: $0.title, detail: $0.detail)
                    }
                } else if r.partner == nil {
                    self.partnerEvents = []
                }
            }
        } catch { /* keep last real data, never invent */ }
    }

    private var lastRingAt: Double = UserDefaults.standard.double(forKey: "lastRingAt")
    func handleRing(_ ring: RingInfo?) {
        guard let ring = ring, ring.at > lastRingAt,
              Date().timeIntervalSince1970 * 1000 - ring.at < 120000 else { return }
        lastRingAt = ring.at
        UserDefaults.standard.set(ring.at, forKey: "lastRingAt")
        for i in 0..<6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.2) {
                AudioServicesPlaySystemSound(SystemSoundID(1005))
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
        let content = UNMutableNotificationContent()
        content.title = "\(ring.fromName) 在找你的手机"
        content.body = "点开佘看看"
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "ring-\(Int(ring.at))", content: content, trigger: nil),
            withCompletionHandler: nil)
    }
    func ringPhone(toId: Int) async -> Bool {
        struct R: Decodable { var ok: Bool }
        do { let _: R = try await api("/api/ring", method: "POST", body: ["toId": toId]); return true }
        catch { return false }
    }
    func sendSignal(toId: Int, text: String) async -> Bool {
        struct R: Decodable { var ok: Bool }
        do { let _: R = try await api("/api/signal", method: "POST",
                                       body: ["toId": toId, "text": text]); return true }
        catch { return false }
    }
    func fetchSignals(since: Double) async -> [SignalDTO] {
        do { let r: SignalsResponse = try await api("/api/signal?since=\(Int(since))")
             return r.signals } catch { return [] }
    }
    func uploadPresence(force: Bool) {
        guard token != nil else { return }
        if !force, let last = lastPresenceUpload,
           Date().timeIntervalSince(last) < 20 { return }
        lastPresenceUpload = Date()
        var body: [String: Any] = [
            "place": placeName, "charging": charging, "network": network,
            "locked": lastLockState ?? !UIApplication.shared.isProtectedDataAvailable,
            "status": displayStatus, "visibility": visibility,
            "deviceModel": deviceModelText, "avatar": avatarConfig.json,
        ]
        if let loc = location { body["lat"] = loc.coordinate.latitude; body["lon"] = loc.coordinate.longitude }
        if let battery = battery { body["battery"] = battery }
        if let steps = stepsToday { body["steps"] = steps }
        if let home = homeCoordinate {
            body["homeLat"] = home.latitude; body["homeLon"] = home.longitude
        } else {
            body["homeLat"] = NSNull(); body["homeLon"] = NSNull()
        }
        if let c = companyCoordinate {
            body["companyLat"] = c.latitude; body["companyLon"] = c.longitude
        } else { body["companyLat"] = NSNull(); body["companyLon"] = NSNull() }
        if let c = schoolCoordinate {
            body["schoolLat"] = c.latitude; body["schoolLon"] = c.longitude
        } else { body["schoolLat"] = NSNull(); body["schoolLon"] = NSNull() }
        Task { let _: OkResponse? = try? await api("/api/presence", method: "POST", body: body) }
    }
    func uploadEvent(icon: String, title: String, detail: String) {
        guard token != nil else { return }
        let item: [String: Any] = ["icon": icon, "title": title, "detail": detail,
                                   "at": Date().timeIntervalSince1970 * 1000]
        Task { let _: OkResponse? = try? await api("/api/events", method: "POST", body: ["items": [item]]) }
    }

    func addFriendByCode(_ code: String) async -> String? {
        do {
            let _: OkResponse = try await api("/api/friends/add", method: "POST", body: ["code": code])
            await refreshMe(); return nil
        } catch { return error.localizedDescription }
    }
    func acceptFriend(_ id: Int) async {
        let _: OkResponse? = try? await api("/api/friends/accept", method: "POST", body: ["id": id])
        await refreshMe()
    }
    func requestCouple(_ id: Int) async -> String? {
        do {
            let _: OkResponse = try await api("/api/couple/request", method: "POST", body: ["id": id])
            await refreshMe(); return nil
        } catch { return error.localizedDescription }
    }
    func acceptCouple(_ id: Int) async {
        let _: OkResponse? = try? await api("/api/couple/accept", method: "POST", body: ["id": id])
        await refreshMe()
    }
    func unbindCouple() async {
        let _: OkResponse? = try? await api("/api/couple/unbind", method: "POST", body: [:])
        await refreshMe()
    }
    var burnBody: [String: Any] { burnOn ? ["burnSeconds": burnSeconds] : [:] }
    func fetchMessages(withId: Int) async -> [ChatMessage] {
        let _: OkResponse? = try? await api("/api/messages/read", method: "POST",
                                            body: ["withId": withId])
        let r: MessagesResponse? = try? await api("/api/messages?withId=\(withId)")
        return r?.messages ?? []
    }
    func sendMessage(toId: Int, text: String) async -> Bool {
        var body: [String: Any] = ["toId": toId, "text": text]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/messages", method: "POST", body: body)
        return r != nil
    }
    func sendImage(toId: Int, base64: String) async -> Bool {
        var body: [String: Any] = ["toId": toId, "kind": "image", "audio": base64]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/messages", method: "POST", body: body)
        return r != nil
    }
    func sendGroupImage(groupId: Int, base64: String) async -> Bool {
        var body: [String: Any] = ["groupId": groupId, "kind": "image", "audio": base64]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/groups/messages", method: "POST", body: body)
        return r != nil
    }
    func recallMessage(id: Int) async -> Bool {
        let r: OkResponse? = try? await api("/api/messages/recall", method: "POST", body: ["id": id])
        return r != nil
    }
    func recallGroupMessage(id: Int) async -> Bool {
        let r: OkResponse? = try? await api("/api/groups/messages/recall", method: "POST", body: ["id": id])
        return r != nil
    }
    func fetchDistanceHistory() async -> [DistancePoint] {
        let r: DistanceHistoryResponse? = try? await api("/api/partner/distance-history")
        return r?.points ?? []
    }
    func fetchCommonFriends(withId: Int) async -> [ServerUser] {
        let r: CommonFriendsResponse? = try? await api("/api/friends/common?withId=\(withId)")
        return r?.common ?? []
    }
    func fetchWatch() async -> WatchState? {
        let r: WatchResponse? = try? await api("/api/watch")
        return r?.watch
    }
    func updateWatch(url: String, playing: Bool, position: Double) async {
        let _: OkResponse? = try? await api("/api/watch", method: "POST",
            body: ["url": url, "playing": playing, "position": position])
    }
    func translate(_ text: String) async -> String? {
        let isChinese = text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        let pair = isChinese ? "zh|en" : "en|zh"
        var comps = URLComponents(string: "https://api.mymemory.translated.net/get")!
        comps.queryItems = [URLQueryItem(name: "q", value: text),
                            URLQueryItem(name: "langpair", value: pair)]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = json["responseData"] as? [String: Any],
              let translated = response["translatedText"] as? String else { return nil }
        return translated
    }
    var commonPlaces: [String] {
        let mine = Set(visitedPlaces)
        let theirs = Set(partnerEvents.compactMap { e -> String? in
            e.title.hasPrefix("到达了") ? String(e.title.dropFirst(3)) : nil
        })
        return Array(mine.intersection(theirs)).sorted()
    }

    func createGroup(name: String, memberIds: [Int]) async -> String? {
        do {
            let _: OkResponse = try await api("/api/groups/create", method: "POST",
                body: ["name": name, "memberIds": memberIds])
            await refreshMe(); return nil
        } catch { return error.localizedDescription }
    }
    func fetchGroupMessages(groupId: Int) async -> [GroupMessage] {
        let r: GroupMessagesResponse? = try? await api("/api/groups/messages?groupId=\(groupId)")
        return r?.messages ?? []
    }
    func sendVoice(toId: Int, audioBase64: String, seconds: Int, transcript: String = "") async -> Bool {
        var body: [String: Any] = ["toId": toId, "kind": "voice", "audio": audioBase64,
                                   "seconds": seconds, "transcript": transcript]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/messages", method: "POST", body: body)
        return r != nil
    }
    func sendGroupVoice(groupId: Int, audioBase64: String, seconds: Int, transcript: String = "") async -> Bool {
        var body: [String: Any] = ["groupId": groupId, "kind": "voice", "audio": audioBase64,
                                   "seconds": seconds, "transcript": transcript]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/groups/messages", method: "POST", body: body)
        return r != nil
    }
    func sendGroupMessage(groupId: Int, text: String) async -> Bool {
        var body: [String: Any] = ["groupId": groupId, "text": text]
        body.merge(burnBody) { _, new in new }
        let r: OkResponse? = try? await api("/api/groups/messages", method: "POST", body: body)
        return r != nil
    }
    // Arrival (home/company/school) + low battery alerts for partner.
    func checkPartnerAlerts() {
        guard let partner = partner, let pp = partner.presence else { return }
        if lowBatteryAlertOn, let b = pp.battery {
            let low = b <= 20 && !(pp.charging ?? false)
            if low && !prevPartnerLowBattery {
                notify("对方电量低", "\(partner.name)电量只剩 \(b)%")
            }
            prevPartnerLowBattery = low
        }
        guard arrivalAlertOn, let lat = pp.lat, let lon = pp.lon else { return }
        let here = CLLocation(latitude: lat, longitude: lon)
        let places: [(String, Double?, Double?)] = [
            ("家", pp.homeLat, pp.homeLon),
            ("公司", pp.companyLat, pp.companyLon),
            ("学校", pp.schoolLat, pp.schoolLon),
        ]
        for (name, pLat, pLon) in places {
            guard let pLat = pLat, let pLon = pLon else { continue }
            let inside = here.distance(from: CLLocation(latitude: pLat, longitude: pLon)) <= 200
            if inside && prevPartnerAtPlace[name] == false {
                notify("到达提醒", "\(partner.name)到\(name)了")
            }
            prevPartnerAtPlace[name] = inside
        }
    }

    // Partner display helpers (real server data, 暂无 when missing)
    var partnerScreenText: String {
        guard let p = partner?.presence, let locked = p.locked else { return "暂无" }
        if locked {
            if let t = p.lastLockAt {
                return "锁屏中 · \(timeText(Date(timeIntervalSince1970: t / 1000))) 锁的"
            }
            return "锁屏中"
        }
        if let t = p.lastUnlockAt {
            return "正在使用 · \(timeText(Date(timeIntervalSince1970: t / 1000))) 解锁"
        }
        return "正在使用"
    }
    var partnerLastOnlineText: String {
        guard let t = partner?.presence?.updatedAt else { return "暂无" }
        let date = Date(timeIntervalSince1970: t / 1000)
        let mins = Int(Date().timeIntervalSince(date) / 60)
        if mins < 2 { return "刚刚在线" }
        if mins < 60 { return "\(mins) 分钟前在线" }
        return "\(timeText(date)) 在线"
    }
    var partnerDistanceText: String? {
        guard let loc = location, let p = partner?.presence,
              let lat = p.lat, let lon = p.lon else { return nil }
        let d = loc.distance(from: CLLocation(latitude: lat, longitude: lon))
        var text = d < 1000 ? "相距 \(Int(d)) 米" : String(format: "相距 %.1f 公里", d / 1000)
        if let at = p.updatedAt {
            let mins = Int(Date().timeIntervalSince1970 - at / 1000) / 60
            if mins >= 5 { text += " · 对方位置\(mins)分钟前" }
        }
        return text
    }
    var partnerHomeText: String {
        guard let p = partner?.presence, let lat = p.lat, let lon = p.lon,
              let hLat = p.homeLat, let hLon = p.homeLon else { return "暂无" }
        let d = CLLocation(latitude: lat, longitude: lon)
            .distance(from: CLLocation(latitude: hLat, longitude: hLon))
        if d <= 200 { return "在家" }
        return d < 1000 ? "离家 \(Int(d)) 米" : String(format: "离家 %.1f 公里", d / 1000)
    }
}

struct RootView: View {
    @StateObject var device = DeviceState()
    var body: some View {
        ZStack {
            if let bg = device.appBackground {
                Image(uiImage: bg).resizable().scaledToFill()
                    .ignoresSafeArea().opacity(0.35)
            }
            TabView {
            MapPage(device: device).tabItem { Label("地图", systemImage: "mappin.and.ellipse") }
            FeedPage(device: device).tabItem { Label("动态", systemImage: "clock") }
            ReportPage(device: device).tabItem { Label("报告", systemImage: "chart.bar") }
            ChatListPage(device: device).tabItem { Label("聊天", systemImage: "bubble.left.and.bubble.right") }
            SharedListPage().tabItem { Label("清单", systemImage: "checklist") }
            }
            .tint(pink)
        }
        .onAppear { device.requestLocation(); device.refreshBattery(); device.checkUpdate() }
        .sheet(item: $device.incomingCall) { call in
            IncomingCallPage(device: device, call: call)
        }
    }
}

// MARK: - Shared bits
func timeText(_ date: Date) -> String {
    let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
    return f.string(from: date)
}
func infoCard(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.caption).foregroundColor(.secondary)
        Text(value).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14).background(pink.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 20))
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct EmptyState: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 36)).foregroundColor(pink.opacity(0.45))
            Text(text).font(.subheadline).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
    }
}

struct NotBoundView: View {
    let what: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "heart.slash").font(.system(size: 40)).foregroundColor(pink.opacity(0.6))
            Text("还没绑定对方").font(.headline)
            Text("绑定后这里看对方的\(what)").font(.subheadline).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48)
    }
}

struct WhoPicker: View {
    @Binding var who: String
    var body: some View {
        Picker("谁的", selection: $who) {
            Text("我的").tag("我的")
            Text("对方的").tag("对方的")
        }.pickerStyle(.segmented)
    }
}

struct DateStrip: View {
    @Binding var selected: Date
    var days: [Date] {
        let cal = Calendar.current
        return (0..<6).reversed().map { cal.date(byAdding: .day, value: -$0, to: cal.startOfDay(for: Date()))! }
    }
    var body: some View {
        HStack(spacing: 8) {
            ForEach(days, id: \.self) { d in
                let isToday = Calendar.current.isDateInToday(d)
                let isSel = Calendar.current.isDate(d, inSameDayAs: selected)
                Button(isToday ? "今天" : "\(Calendar.current.component(.day, from: d))") { selected = d }
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(isSel ? Color(red: 0.75, green: 0.92, blue: 0.45) : Color.gray.opacity(0.1))
                    .foregroundColor(.primary).clipShape(Capsule())
            }
        }
    }
}

// MARK: - Map page: own real location only until someone is bound
struct MapPage: View {
    @ObservedObject var device: DeviceState
    @State private var camera: MapCameraPosition = .automatic
    @State private var expanded = false
    @State private var dragOffset: CGFloat = 0
    @State private var showBindPage = false
    @State private var showAnniversaryPicker = false
    @State private var anniversaryDraft = Date()
    @State private var centeredOnce = false
    @State private var showTrack = false
    @State private var showSettings = false
    @State private var satellite = false
    @State private var showPartnerCard = false
    @State private var tappedFriend: FriendInfo? = nil
    @State private var showMyCard = false
    @AppStorage("nightMapOn") private var nightMapOn = true
    @State private var showWatch = false
    @State private var showVideoCall = false
    @State private var showARFind = false
    @State private var showFindPhone = false
    @State private var callMode: String? = nil
    @State private var showAvatarCreator = false
    @State private var showDiscover = false
    @State private var showShareParse = false

    // Tap any person on the map (me now; partner/friends once bound) to zoom to them.
    func zoom(to coordinate: CLLocationCoordinate2D) {
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = .region(MKCoordinateRegion(center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)))
        }
    }
    func personBubble(initial: String, label: String, color: Color, action: String = "", avatar: AvatarConfig? = nil) -> some View {
        MapCharacterView(initial: initial, label: label, color: color, action: action, avatar: avatar)
    }
    func mapAction(status: String?, charging: Bool?, speedKmh: Int = 0) -> String {
        if status == "开车中" { return "car" }
        if status == "睡觉" { return "sleep" }
        if charging == true { return "charge" }
        if speedKmh >= 2 { return "walk" }
        if status == "忙碌" { return "busy" }
        return ""
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Map(position: $camera) {
                    // Me: same avatar bubble as partner/friends, no blue-dot special case.
                    if let loc = device.location {
                        Annotation("我", coordinate: loc.coordinate) {
                            personBubble(initial: "我",
                                label: "我" + (device.battery.map { " \($0)%" } ?? "")
                                    + (device.displayStatus != "无" ? " · \(device.displayStatus)" : ""),
                                color: pink,
                                action: mapAction(status: device.displayStatus, charging: device.charging, speedKmh: device.speedKmh), avatar: device.avatarConfig)
                                .onTapGesture { zoom(to: loc.coordinate); showMyCard = true }
                        }
                    }
                    if let partner = device.partner, let pp = partner.presence,
                       let lat = pp.lat, let lon = pp.lon {
                        let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                        Annotation(partner.name, coordinate: coord) {
                            personBubble(initial: String(partner.name.prefix(1)),
                                label: partner.name + (pp.battery.map { " \($0)%" } ?? "")
                                    + ((pp.status ?? "无") != "无" ? " · \(pp.status!)" : ""),
                                color: Color(red: 0.45, green: 0.85, blue: 0.55),
                                action: mapAction(status: pp.status, charging: pp.charging), avatar: AvatarConfig.from(json: pp.avatar))
                                .onTapGesture { zoom(to: coord); showPartnerCard = true }
                        }
                    }
                    ForEach(device.serverFriends.filter { $0.status == "accepted" && $0.id != device.partner?.id }) { f in
                        if let pp = f.presence, let lat = pp.lat, let lon = pp.lon {
                            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                            Annotation(f.name, coordinate: coord) {
                                personBubble(initial: String(f.name.prefix(1)),
                                    label: f.name + (pp.battery.map { " \($0)%" } ?? "")
                                        + ((pp.status ?? "无") != "无" ? " · \(pp.status!)" : ""),
                                    color: Color(red: 0.35, green: 0.65, blue: 0.95),
                                    action: mapAction(status: pp.status, charging: pp.charging), avatar: AvatarConfig.from(json: pp.avatar))
                                    .onTapGesture { zoom(to: coord); tappedFriend = f }
                            }
                        }
                    }
                }
                .mapStyle(satellite ? .hybrid : .standard)
                .environment(\.colorScheme, (nightMapOn && device.isNightHere && !satellite) ? .dark : .light)
                .ignoresSafeArea(edges: .top)
                .onChange(of: device.location?.coordinate.latitude) { _, _ in
                    if !centeredOnce, let loc = device.location {
                        centeredOnce = true
                        withAnimation(.easeInOut(duration: 0.6)) {
                            camera = .region(MKCoordinateRegion(center: loc.coordinate,
                                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)))
                        }
                    }
                }
                VStack(spacing: 0) {
                    header
                    if let updateURL = device.updateURL, let url = URL(string: updateURL) {
                        Link(destination: url) {
                            Label("有新版本，点这里更新", systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.bold()).foregroundColor(.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(pink).clipShape(Capsule())
                        }.padding(.horizontal, 12).padding(.top, 8)
                    }
                    if device.authStatus != .authorizedAlways || !device.preciseLocation {
                        permissionBanner
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 12) {
                        Button { satellite.toggle() } label: {
                            Image(systemName: satellite ? "map.fill" : "globe.asia.australia.fill")
                                .font(.title3).foregroundColor(pink)
                                .frame(width: 52, height: 52).background(.white).clipShape(Circle())
                                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                        }.buttonStyle(PressStyle())
                        Button { showARFind = true } label: {
                            Image(systemName: "camera.viewfinder").font(.title3).foregroundColor(pink)
                                .frame(width: 52, height: 52).background(.white).clipShape(Circle())
                                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                        }.buttonStyle(PressStyle())
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape.fill").font(.title3).foregroundColor(pink)
                                .frame(width: 52, height: 52).background(.white).clipShape(Circle())
                                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                        }.buttonStyle(PressStyle())
                        Button {
                            if let loc = device.location { zoom(to: loc.coordinate) }
                            else { device.requestLocation() }
                        } label: {
                            Image(systemName: "location.fill").font(.title3).foregroundColor(pink)
                                .frame(width: 52, height: 52).background(.white).clipShape(Circle())
                                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                        }.buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 12)
                    sheet
                        .padding(.bottom, 96)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showBindPage) {
                NavigationStack { BindPage(device: device) }
            }
            .sheet(isPresented: $showAnniversaryPicker) {
                VStack(spacing: 16) {
                    Text("纪念日").font(.headline)
                    DatePicker("在一起的日子", selection: $anniversaryDraft, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                    Button("保存") {
                        device.setAnniversary(anniversaryDraft)
                        showAnniversaryPicker = false
                    }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(pink).foregroundColor(.white).clipShape(Capsule())
                    if device.anniversary != nil {
                        Button("清除", role: .destructive) {
                            device.setAnniversary(nil)
                            showAnniversaryPicker = false
                        }
                    }
                }.padding(20).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showTrack) { TrackPage(device: device) }
            .sheet(isPresented: $showSettings) { SettingsPage(device: device) }
            .sheet(isPresented: $showPartnerCard) { PartnerCardPage(device: device) }
            .sheet(item: $tappedFriend) { f in FriendCardPage(device: device, friend: f) }
            .sheet(isPresented: $showMyCard) { MyCardPage(device: device) }
            .sheet(isPresented: $showWatch) { WatchTogetherPage(device: device) }
            .sheet(isPresented: $showVideoCall) { VideoCallPage(device: device) }
            .fullScreenCover(isPresented: $showARFind) { ARFindPage(device: device) }
            .sheet(isPresented: $showFindPhone) { FindPhonePage(device: device) }
            .sheet(isPresented: $showAvatarCreator) { AvatarCreatorPage(device: device) }
            .sheet(isPresented: $showDiscover) { DiscoverPage(device: device) }
            .sheet(isPresented: $showShareParse) { ShareParsePage() }
            .sheet(item: Binding(get: { callMode.map { CallModeItem(mode: $0) } },
                                 set: { if $0 == nil { callMode = nil } })) { item in
                CallPickerPage(device: device, mode: item.mode)
            }
        }
    }


    var permissionBanner: some View {
        Button {
            if device.authStatus == .notDetermined { device.requestLocation() }
            else if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "location.slash.fill")
                Text(device.authStatus == .notDetermined
                     ? "定位还没开启，点这里开启才能看到自己"
                     : (!device.preciseLocation
                        ? "精确位置没开，位置会不准，点这里去设置开启"
                        : (device.authStatus == .authorizedWhenInUse
                           ? "定位选始终允许，后台才能记位置和锁屏解锁，点这里去设置"
                           : "定位权限没开，点这里去设置开启")))
                    .font(.subheadline.bold())
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundColor(.white).padding(14)
            .background(pink).clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(.horizontal, 12).padding(.top, 8)
    }

    func headerAvatar(_ initial: String, _ color: Color) -> some View {
        ZStack {
            Circle().fill(color).frame(width: 48, height: 48)
                .overlay(Circle().stroke(
                    LinearGradient(colors: device.isBound ? device.coupleFrameColors
                                   : [pink, Color(red: 0.45, green: 0.85, blue: 0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: device.isBound ? CGFloat(2 + device.coupleLevel) : 3))
                .shadow(color: pink.opacity(0.35), radius: 6, y: 2)
            Text(initial).font(.headline.bold()).foregroundColor(.white)
        }
    }
    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("佘").font(.headline.bold()).foregroundColor(pink)
                Text(device.partner.map { "和\($0.name)绑定中" } ?? "还没绑定对方")
                    .font(.system(size: 26, weight: .bold))
                Text(device.partner == nil
                     ? "我在\(device.placeName)"
                     : "\(device.partnerDistanceText ?? "对方位置暂无") · \(device.partnerScreenText)")
                    .font(.caption).foregroundColor(.secondary)
                Text(accuracyLine).font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            if device.isBound {
                // Bound couple: two avatars, heart between, ECG line beating beside.
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        headerAvatar("我", pink)
                        BeatingHeart(size: 24)
                        headerAvatar(String((device.partner?.name ?? "她").prefix(1)),
                                     Color(red: 0.45, green: 0.85, blue: 0.55))
                    }
                    ECGLine().frame(width: 110, height: 24)
                    Text(device.partnerDistanceText ?? "距离暂无")
                        .font(.caption.bold()).foregroundColor(pink)
                    Text("Lv.\(device.coupleLevel) \(device.coupleLevelTitle) · 第\(device.coupleDays)天")
                        .font(.caption2.bold()).foregroundColor(.secondary)
                }
            } else {
                // Unbound: only my avatar, no fake partner.
                VStack(spacing: 4) {
                    headerAvatar("我", pink)
                    Text("等待绑定").font(.caption2).foregroundColor(.secondary)
                }
            }
        }
        .padding(16)
        .background(LinearGradient(colors: [mint, Color.white.opacity(0.92)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12).padding(.top, 8)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }

    var accuracyLine: String {
        var parts: [String] = []
        if let a = device.accuracyMeters { parts.append("定位精度 ±\(a) 米") }
        if let t = device.lastLocationAt { parts.append("\(timeText(t)) 更新") }
        if device.displayStatus != "无" { parts.append(device.displayStatus) }
        return parts.isEmpty ? "定位中" : parts.joined(separator: " · ")
    }
    var batteryText: String { device.battery.map { "约\($0)%" } ?? "—" }
    var stepsText: String { device.stepsToday.map { "\($0) 步" } ?? "暂无" }

    var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Drag handle: pull up to expand, pull down to collapse, tap toggles.
            VStack(spacing: 10) {
                Capsule().fill(Color.gray.opacity(0.35)).frame(width: 48, height: 5)
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(pink.opacity(0.85)).frame(width: 56, height: 56)
                        Image(systemName: "person.fill").font(.title3).foregroundColor(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("我").font(.title3.bold())
                            Text(device.partner.map { "情侣 · \($0.name)" } ?? "还没绑定对方")
                                .font(.caption.bold()).foregroundColor(pink)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(pink.opacity(0.12)).clipShape(Capsule())
                        }
                        HStack(spacing: 6) {
                            Text("\(device.placeName) · \(device.stayDurationText)")
                                .font(.subheadline).foregroundColor(.secondary)
                            if device.displayStatus != "无" {
                                Text(device.displayStatus).font(.caption.bold()).foregroundColor(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(pink).clipShape(Capsule())
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(batteryText).font(.title2.bold()).foregroundColor(pink)
                        Text(device.charging ? "我的电量 · 充电中" : "我的电量")
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { dragOffset = $0.translation.height }
                    .onEnded { v in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            if v.translation.height < -40 { expanded = true }
                            else if v.translation.height > 40 { expanded = false }
                            dragOffset = 0
                        }
                    }
            )
            .onTapGesture { withAnimation { expanded.toggle() } }

            if !expanded {
                HStack(spacing: 10) {
                    infoCard("我的网络", device.network)
                    infoCard("我这边天气", device.weatherText ?? "暂无")
                    infoCard("我的步数", stepsText)
                    infoCard("手机型号", device.deviceModelText)
                    if device.isDriving { infoCard("车速", "\(device.speedKmh) km/h") }
                }
            } else {
                // Core only, one screen, no long scrolling. Settings live in SettingsPage.
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        infoCard("我的网络", device.network)
                        infoCard("我这边天气", device.weatherText ?? "暂无")
                        infoCard("我的步数", stepsText)
                        if device.isDriving { infoCard("车速", "\(device.speedKmh) km/h") }
                    }
                    HStack(spacing: 10) {
                        infoCard("在这个位置", device.stayDurationText)
                        infoCard("睡眠", device.sleepText ?? "暂无")
                        infoCard("手机型号", device.deviceModelText)
                        if let partner = device.partner {
                            infoCard("对方型号", partner.presence?.deviceModel ?? "暂无")
                        }
                    }
                    HStack(spacing: 10) {
                        infoCard("我这边日出日落", device.mySunText)
                        if device.partner != nil {
                            infoCard("她那边几点", device.partnerTimeText)
                            infoCard("她那边日出日落", device.partnerSunText)
                        }
                    }
                    if let partner = device.partner, let pp = partner.presence,
                       let lat = pp.lat, let lon = pp.lon {
                        Button {
                            if let url = URL(string: "http://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=d") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("导航到\(partner.name)（苹果地图）", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(Color(red: 0.45, green: 0.85, blue: 0.55))
                                .foregroundColor(.white).clipShape(Capsule())
                        }.buttonStyle(PressStyle())
                    }
                    HStack(spacing: 10) {
                        bigButton("AR找人", "camera.viewfinder") { showARFind = true }
                        if device.isBound {
                            bigButton("一起看视频", "play.rectangle.fill") { showWatch = true }
                        }
                    }
HStack(spacing: 10) {
                        bigButton("捏小人", "person.crop.circle.badge.plus") { showAvatarCreator = true }
                        bigButton("发现", "safari.fill") { showDiscover = true }
                    }
                    HStack(spacing: 10) {
                        bigButton("分享解析", "link.circle.fill") { showShareParse = true }
                    }
                    HStack(spacing: 10) {
                        smallButton("轨迹", "map.fill") { showTrack = true }
                                                ShareLink(item: device.emergencyText) {
                            Label("紧急求助", systemImage: "sos.circle.fill")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(Color.red.opacity(0.12)).foregroundColor(.red)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.1), radius: 16, y: -4)
        .offset(y: max(-60, min(60, dragOffset)) * 0.4)
    }

    func bigButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(pink).foregroundColor(.white).clipShape(Capsule())
        }.buttonStyle(PressStyle())
    }
    func smallButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.bold())
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(pink.opacity(0.12)).foregroundColor(pink).clipShape(Capsule())
        }.buttonStyle(PressStyle())
    }
}


// MARK: - AR find partner: camera + floating avatar bubble + arrow to her bearing
final class CameraPreviewView: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer?
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}
struct CameraPreview: UIViewRepresentable {
    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView(frame: .zero)
        view.backgroundColor = .black
        let session = AVCaptureSession()
        session.sessionPreset = .high
        if let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) {
            session.addInput(input)
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = UIScreen.main.bounds
        view.layer.addSublayer(layer)
        view.previewLayer = layer
        context.coordinator.session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        return view
    }
    func updateUIView(_ view: CameraPreviewView, context: Context) {
        view.previewLayer?.frame = view.bounds
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator {
        var session: AVCaptureSession?
        deinit { session?.stopRunning() }
    }
}

struct FindPhonePage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) private var dismiss
    @State private var sentTo: Int? = nil
    var candidates: [(id: Int, name: String, isPartner: Bool)] {
        var list: [(Int, String, Bool)] = []
        if let partner = device.partner { list.append((partner.id, partner.name, true)) }
        for f in device.serverFriends where f.status == "accepted" && f.id != device.partner?.id {
            list.append((f.id, f.name, false))
        }
        return list
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if candidates.isEmpty {
                        EmptyState(icon: "person.2", text: "暂无好友")
                    }
                    ForEach(candidates, id: \.id) { c in
                        Button {
                            Task { if await device.ringPhone(toId: c.id) { sentTo = c.id } }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(pink).frame(width: 52, height: 52)
                                    Text(String(c.name.prefix(1))).font(.headline.bold()).foregroundColor(.white)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.headline).foregroundColor(.primary)
                                    Text(c.isPartner ? "情侣" : "好友").font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Label(sentTo == c.id ? "已响铃" : "响铃",
                                      systemImage: "bell.and.waves.left.and.right.fill")
                                    .font(.subheadline.bold()).foregroundColor(pink)
                            }
                            .padding(14).background(Color.gray.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(PressStyle())
                    }
                }.padding(16)
            }
            .navigationTitle("找对方手机")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct ARFindPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) private var dismiss
    @State private var cameraOK = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var selectedId: Int? = nil

    // Anyone accepted: partner first, then friends. Pick who to find.
    var candidates: [(id: Int, name: String, presence: PresenceInfo?)] {
        var list: [(Int, String, PresenceInfo?)] = []
        if let partner = device.partner { list.append((partner.id, partner.name, partner.presence)) }
        for f in device.serverFriends where f.status == "accepted" && f.id != device.partner?.id {
            list.append((f.id, f.name, f.presence))
        }
        return list
    }
    var selected: (id: Int, name: String, presence: PresenceInfo?)? {
        candidates.first { $0.id == selectedId } ?? candidates.first
    }
    var target: (name: String, coord: CLLocationCoordinate2D, battery: Int?, status: String?)? {
        guard let sel = selected, let pp = sel.presence,
              let lat = pp.lat, let lon = pp.lon else { return nil }
        return (sel.name, CLLocationCoordinate2D(latitude: lat, longitude: lon), pp.battery, pp.status)
    }
    var distanceMeters: Double? {
        guard let loc = device.location, let t = target else { return nil }
        return loc.distance(from: CLLocation(latitude: t.coord.latitude, longitude: t.coord.longitude))
    }
    var distanceText: String {
        guard let d = distanceMeters else { return "距离暂无" }
        return d < 1000 ? "\(Int(d)) 米" : String(format: "%.1f 公里", d / 1000)
    }
    // Bearing from me to her, degrees clockwise from north.
    var bearing: Double? {
        guard let loc = device.location, let t = target else { return nil }
        let lat1 = loc.coordinate.latitude * .pi / 180
        let lat2 = t.coord.latitude * .pi / 180
        let dLon = (t.coord.longitude - loc.coordinate.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        var deg = atan2(y, x) * 180 / .pi
        if deg < 0 { deg += 360 }
        return deg
    }
    // How far to turn: negative = she is to my left, positive = right.
    var relativeBearing: Double? {
        guard let b = bearing, let h = device.headingDegrees else { return nil }
        var r = b - h
        while r > 180 { r -= 360 }
        while r < -180 { r += 360 }
        return r
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreview().ignoresSafeArea()
                if !cameraOK {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill").font(.largeTitle).foregroundColor(.white)
                        Text("开相机才能 AR 找人").foregroundColor(.white).font(.headline)
                        Button("开启相机") {
                            AVCaptureDevice.requestAccess(for: .video) { ok in
                                DispatchQueue.main.async { cameraOK = ok }
                            }
                        }.font(.headline).padding(.horizontal, 24).padding(.vertical, 12)
                            .background(pink).foregroundColor(.white).clipShape(Capsule())
                    }
                }
                if let t = target {
                    // Floating avatar bubble: slides left/right with her real bearing.
                    let rel = relativeBearing ?? 0
                    let clamped = max(-70.0, min(70.0, rel))
                    let xOff = CGFloat(clamped / 70.0) * (geo.size.width / 2 - 70)
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(pink).frame(width: 84, height: 84)
                                .overlay(Circle().stroke(.white, lineWidth: 4))
                                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                            Image(systemName: "heart.fill").font(.title).foregroundColor(.white)
                            Text(String(t.name.prefix(1))).font(.caption.bold())
                                .foregroundColor(.white).offset(y: 26)
                        }
                        Text(distanceText).font(.headline.bold()).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(pink).clipShape(Capsule())
                        Image(systemName: "arrowtriangle.down.fill")
                            .foregroundColor(pink).font(.title3)
                    }
                    .position(x: geo.size.width / 2 + xOff, y: geo.size.height * 0.34)
                    // Big arrow pointing the way to turn toward her.
                    VStack {
                        Spacer()
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 76)).foregroundColor(pink)
                            .background(Circle().fill(.white).frame(width: 64, height: 64))
                            .rotationEffect(.degrees(rel))
                            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                        Text(abs(rel) < 15 ? "就在前方" : (rel > 0 ? "往右转" : "往左转"))
                            .font(.headline.bold()).foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Color.black.opacity(0.45)).clipShape(Capsule())
                            .padding(.top, 8)
                        Spacer().frame(height: 120)
                    }
                    // Bottom card: her name, battery, distance.
                    VStack {
                        Spacer()
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(pink).frame(width: 52, height: 52)
                                Text(String(t.name.prefix(1))).font(.headline.bold()).foregroundColor(.white)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.name).font(.title3.bold())
                                Text([t.battery.map { "电量 \($0)%" },
                                      (t.status ?? "无") != "无" ? t.status : nil,
                                      (selected?.id == device.partner?.id ? device.partnerScreenText : nil)]
                                     .compactMap { $0 }.joined(separator: " · "))
                                    .font(.subheadline).foregroundColor(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(distanceText).font(.title3.bold()).foregroundColor(pink)
                                Text("相距").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .padding(16).background(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .shadow(color: .black.opacity(0.25), radius: 14, y: 4)
                        .padding(.horizontal, 14).padding(.bottom, 18)
                    }
                } else {
                    VStack {
                        Spacer()
                        Text(candidates.isEmpty ? "暂无好友" : "对方位置暂无")
                            .font(.headline.bold()).foregroundColor(.white)
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Color.black.opacity(0.5)).clipShape(Capsule())
                        Spacer().frame(height: 130)
                    }
                }
                VStack {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.headline.bold()).foregroundColor(.black)
                                .frame(width: 44, height: 44).background(.white).clipShape(Circle())
                                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                        }
                        Spacer()
                        Text("AR找人").font(.headline.bold()).foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Color.black.opacity(0.45)).clipShape(Capsule())
                        Spacer()
                        Color.clear.frame(width: 44, height: 44)
                    }
                    .padding(.horizontal, 16).padding(.top, 10)
                    if !candidates.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(candidates, id: \.id) { c in
                                    Button { selectedId = c.id } label: {
                                        Text(c.name).font(.subheadline.bold())
                                            .padding(.horizontal, 16).padding(.vertical, 9)
                                            .background((selected?.id == c.id) ? pink : Color.black.opacity(0.45))
                                            .foregroundColor(.white).clipShape(Capsule())
                                    }
                                }
                            }.padding(.horizontal, 16)
                        }.padding(.top, 10)
                    }
                    Spacer()
                }
            }
        }
        .onAppear {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .video) { ok in
                    DispatchQueue.main.async { cameraOK = ok }
                }
            }
            device.requestLocation()
        }
    }
}

// MARK: - Feed: mine (real own events) / partner (not bound)
struct FeedPage: View {
    @ObservedObject var device: DeviceState
    @State private var who = "我的"
    @State private var day = Calendar.current.startOfDay(for: Date())
    var dayEvents: [OwnEvent] {
        device.events
            .filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
            .sorted { $0.date > $1.date }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    WhoPicker(who: $who)
                    if who == "对方的" {
                        if device.partner == nil {
                            NotBoundView(what: "动态")
                        } else {
                            DateStrip(selected: $day)
                            let pEvents = device.partnerEvents
                                .filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
                                .sorted { $0.date > $1.date }
                            if pEvents.isEmpty {
                                EmptyState(icon: "clock", text: "对方这天暂无记录")
                            }
                            ForEach(pEvents) { e in
                                HStack(spacing: 14) {
                                    Image(systemName: e.icon).font(.title3).foregroundColor(pink)
                                        .frame(width: 52, height: 52).background(pink.opacity(0.1))
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(e.title).font(.headline)
                                        if !e.detail.isEmpty {
                                            Text(e.detail).font(.caption).foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Text(timeText(e.date)).font(.caption).foregroundColor(.secondary)
                                }
                                .padding(14).background(.white).clipShape(RoundedRectangle(cornerRadius: 20))
                            }
                        }
                    } else {
                        DateStrip(selected: $day)
                        if dayEvents.isEmpty {
                            EmptyState(icon: "clock", text: "这天暂无记录")
                        }
                        ForEach(dayEvents) { e in
                            HStack(spacing: 14) {
                                Image(systemName: e.icon).font(.title3).foregroundColor(pink)
                                    .frame(width: 52, height: 52).background(pink.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(e.title).font(.headline)
                                    if !e.detail.isEmpty {
                                        Text(e.detail).font(.caption).foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                Text(timeText(e.date))
                            }
                            .padding(14).background(.white).clipShape(RoundedRectangle(cornerRadius: 20))
                        }
                    }
                }.padding(16)
            }
            .background(pageBg)
            .navigationTitle("动态")
        }
    }
}

// MARK: - Report: mine (real readings) / partner (not bound)
struct ReportPage: View {
    @ObservedObject var device: DeviceState
    @State private var who = "我的"
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var daySteps: Int? = nil
    @State private var daySleep: String? = nil
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    WhoPicker(who: $who)
                    if who == "对方的" {
                        if let partner = device.partner {
                            let pp = partner.presence
                            card("\(partner.name)的手机", device.partnerScreenText)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                infoCard("最后在线", device.partnerLastOnlineText)
                                infoCard("对方电量", (pp?.battery.map { "\($0)%" } ?? "暂无")
                                         + ((pp?.charging ?? false) ? " · 充电中" : ""))
                                infoCard("对方在哪", pp?.place ?? "暂无")
                                infoCard("相距", device.partnerDistanceText ?? "暂无")
                                infoCard("对方步数", pp?.steps.map { "\($0) 步" } ?? "暂无")
                                infoCard("对方网络", pp?.network ?? "暂无")
                                infoCard("到家离家（情侣互看）", device.partnerHomeText)
                                infoCard("对方状态", pp?.status ?? "暂无")
                                infoCard("对方亮屏时长（估算）",
                                         device.screenEstimateText(events: device.partnerEvents, on: Date()))
                                infoCard("对方打开佘次数",
                                         "\(device.openAppCount(events: device.partnerEvents, on: Date())) 次")
                            }
                            DistanceHistoryView(device: device)
                            Text("共同去过的地方").font(.headline)
                            Text(device.commonPlaces.isEmpty ? "暂无"
                                 : device.commonPlaces.joined(separator: "、"))
                                .foregroundColor(.secondary)
                        } else {
                            NotBoundView(what: "报告")
                        }
                    } else {
                        DateStrip(selected: $day)
                        card("我的步数", daySteps.map { "\($0) 步" } ?? "暂无")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            infoCard("我的电量", (device.battery.map { "\($0)%" } ?? "—") + (device.charging ? " · 充电中" : ""))
                            infoCard("我的网络", device.network)
                            infoCard("我这边天气", device.weatherText ?? "暂无")
                            infoCard("我在哪", device.placeName)
                            infoCard("解锁次数（本机记录）", device.unlockText(on: day))
                            infoCard("睡眠", daySleep ?? "暂无")
                            infoCard("亮屏时长（估算）",
                                     device.screenEstimateText(events: device.events, on: day))
                            infoCard("打开佘次数",
                                     "\(device.openAppCount(events: device.events, on: day)) 次")
                        }
                        Text("敏感记录").font(.headline)
                        row("定位权限", authText)
                        row("关定位", device.authStatus == .denied || device.authStatus == .restricted ? "已关闭" : "未关闭")
                    }
                }.padding(16)
            }
            .background(pageBg)
            .navigationTitle("手机报告")
            .onAppear { loadSteps() }
            .onChange(of: day) { _, _ in loadSteps() }
        }
    }
    var authText: String {
        switch device.authStatus {
        case .authorizedWhenInUse, .authorizedAlways: return "已开启"
        case .denied, .restricted: return "已关闭"
        default: return "未开启"
        }
    }
    func loadSteps() {
        device.steps(on: day) { daySteps = $0 }
        device.loadSleep(on: day) { text in DispatchQueue.main.async { daySleep = text } }
    }
    func card(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.caption).foregroundColor(.secondary)
            Text(v).font(.system(size: 32, weight: .bold)).foregroundColor(pink)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white).clipShape(RoundedRectangle(cornerRadius: 24))
    }
    func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a).font(.subheadline.bold()); Spacer(); Text(b).font(.caption).foregroundColor(.secondary) }
            .padding(14).background(.white).clipShape(RoundedRectangle(cornerRadius: 16))
    }
}


// MARK: - WeChat-style hold-to-talk voice inside chat
final class ChatVoiceRecorder: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var recording = false
    @Published var seconds = 0
    @Published var playingId: Int? = nil
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var fileURL: URL?

    func start() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self, granted else { return }
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                try? session.setActive(true)
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("chat-voice-\(Int(Date().timeIntervalSince1970)).m4a")
                self.fileURL = url
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: 22050,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
                ]
                self.recorder = try? AVAudioRecorder(url: url, settings: settings)
                if self.recorder?.record() == true {
                    self.recording = true
                    self.seconds = 0
                    self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                        self?.seconds += 1
                    }
                }
            }
        }
    }
    func stop(completion: @escaping (String, Int, String) -> Void) {
        recorder?.stop(); recorder = nil
        timer?.invalidate(); timer = nil
        let wasRecording = recording
        recording = false
        guard wasRecording, seconds >= 1, let url = fileURL,
              let data = try? Data(contentsOf: url) else { return }
        let base64 = data.base64EncodedString()
        let secs = seconds
        // Voice to text on device (Chinese first), empty when it cannot hear.
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized,
                  let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
                  recognizer.isAvailable else {
                DispatchQueue.main.async { completion(base64, secs, "") }
                return
            }
            let request = SFSpeechURLRecognitionRequest(url: url)
            recognizer.recognitionTask(with: request) { result, error in
                if let result = result, result.isFinal {
                    DispatchQueue.main.async {
                        completion(base64, secs, result.bestTranscription.formattedString)
                    }
                } else if error != nil {
                    DispatchQueue.main.async { completion(base64, secs, "") }
                }
            }
        }
    }
    func cancel() {
        recorder?.stop(); recorder = nil
        timer?.invalidate(); timer = nil
        recording = false
    }
    func play(id: Int, base64: String?) {
        if playingId == id { player?.stop(); playingId = nil; return }
        guard let base64 = base64, let data = Data(base64Encoded: base64) else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player = try? AVAudioPlayer(data: data)
        player?.delegate = self
        if player?.play() == true { playingId = id }
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.playingId = nil }
    }
}

struct VoiceBubble: View {
    let seconds: Int
    let mine: Bool
    let playing: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: playing ? "stop.fill" : "speaker.wave.2.fill")
            Text("\(max(seconds, 1))\"").font(.headline)
            Capsule().fill(mine ? Color.white.opacity(0.6) : pink.opacity(0.5))
                .frame(width: CGFloat(min(120, 30 + seconds * 8)), height: 5)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(mine ? pink : Color.gray.opacity(0.15))
        .foregroundColor(mine ? .white : .primary)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct HoldToTalkBar: View {
    @ObservedObject var recorder: ChatVoiceRecorder
    let onSend: (String, Int, String) -> Void
    var body: some View {
        Text(recorder.recording ? "松开发送 \(recorder.seconds) 秒" : "按住说话")
            .font(.headline)
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(recorder.recording ? pink.opacity(0.25) : Color.gray.opacity(0.12))
            .foregroundColor(recorder.recording ? pink : .primary)
            .clipShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !recorder.recording { recorder.start() }
                    }
                    .onEnded { _ in
                        recorder.stop { base64, secs, transcript in
                            onSend(base64, secs, transcript)
                        }
                    }
            )
    }
}


// MARK: - One chat message: text / sticker / voice+transcript / image,
// read receipt, burn label, translate, recall via long press.
struct MessageContentView: View {
    @ObservedObject var device: DeviceState
    @ObservedObject var recorder: ChatVoiceRecorder
    let id: Int
    let mine: Bool
    let text: String
    let kind: String?
    let seconds: Int?
    let audio: String?
    let transcript: String?
    let readAt: Double?
    let recalled: Bool?
    let burnSeconds: Int?
    let at: Double
    let onRecall: () -> Void
    @State private var translated: String? = nil

    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
            if recalled == true {
                Text("已撤回").font(.subheadline).foregroundColor(.secondary)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.gray.opacity(0.12)).clipShape(Capsule())
            } else if kind == "voice" {
                VoiceBubble(seconds: seconds ?? 1, mine: mine,
                            playing: recorder.playingId == id)
                    .onTapGesture { recorder.play(id: id, base64: audio) }
                if let transcript = transcript, !transcript.isEmpty {
                    Text(transcript).font(.caption).foregroundColor(.secondary)
                        .frame(maxWidth: 240, alignment: mine ? .trailing : .leading)
                }
            } else if kind == "image", let audio = audio,
                      let data = Data(base64Encoded: audio),
                      let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: 220, maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                Text(text.hasPrefix("[贴图]") ? String(text.dropFirst(4)) : text)
                    .font(text.hasPrefix("[贴图]") ? .system(size: 56) : .body)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(mine ? pink : Color.gray.opacity(0.15))
                    .foregroundColor(mine ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                if !text.hasPrefix("[贴图]") {
                    if let translated = translated {
                        Text(translated).font(.caption).foregroundColor(.secondary)
                            .frame(maxWidth: 240, alignment: mine ? .trailing : .leading)
                    } else {
                        Button("翻译") {
                            Task { translated = await device.translate(text) }
                        }.font(.caption).foregroundColor(pink)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(timeText(Date(timeIntervalSince1970: at / 1000)))
                    .font(.caption2).foregroundColor(.secondary)
                if let burn = burnSeconds {
                    Label(burn == 0 ? "阅后即焚" : "\(burn)秒焚", systemImage: "flame.fill")
                        .font(.caption2).foregroundColor(.orange)
                }
                if mine && recalled != true {
                    Text(readAt != nil ? "已读" : "未读")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
        }
        .contextMenu {
            if mine && recalled != true {
                Button(role: .destructive) { onRecall() } label: {
                    Label("撤回", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }
}

func compressedImageBase64(_ data: Data) -> String? {
    guard let image = UIImage(data: data) else { return nil }
    let maxSide: CGFloat = 900
    let scale = min(1, maxSide / max(image.size.width, image.size.height))
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: size)
    let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    return resized.jpegData(compressionQuality: 0.55)?.base64EncodedString()
}

// MARK: - Chat: couple pinned, real messages via backend
struct ChatListPage: View {
    @ObservedObject var device: DeviceState
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let partner = device.partner {
                        NavigationLink { ChatPage(device: device, otherId: partner.id, otherName: partner.name) } label: {
                            HStack(spacing: 12) {
                                ZStack { Circle().fill(pink.opacity(0.85)).frame(width: 52, height: 52)
                                    Text(String(partner.name.prefix(1))).font(.headline.bold()).foregroundColor(.white) }
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(partner.name).font(.headline)
                                        Text("置顶").font(.caption2.bold()).foregroundColor(pink)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(pink.opacity(0.12)).clipShape(Capsule())
                                    }
                                    Text(device.partnerScreenText).font(.caption).foregroundColor(.secondary)
                                }
                            }.padding(.vertical, 4)
                        }
                    } else {
                        NavigationLink { BindPage(device: device) } label: {
                            HStack(spacing: 12) {
                                ZStack { Circle().fill(pink.opacity(0.85)).frame(width: 52, height: 52)
                                    Image(systemName: "heart.fill").foregroundColor(.white) }
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text("情侣").font(.headline)
                                        Text("置顶").font(.caption2.bold()).foregroundColor(pink)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(pink.opacity(0.12)).clipShape(Capsule())
                                    }
                                    Text("还没绑定对方，点这里绑定").font(.caption).foregroundColor(.secondary)
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                } header: { Text("置顶") }
                Section {
                    if device.account == nil {
                        NavigationLink { AccountPage(device: device) } label: {
                            Label("注册 / 登录账号", systemImage: "person.crop.circle.badge.plus")
                        }
                    }
                    ForEach(device.serverFriends) { f in
                        if f.status == "accepted" {
                            NavigationLink { ChatPage(device: device, otherId: f.id, otherName: f.name) } label: {
                                friendRow(f)
                            }
                        } else if f.incoming {
                            HStack(spacing: 12) {
                                friendRow(f)
                                Spacer()
                                Button("同意") { Task { await device.acceptFriend(f.id) } }
                                    .font(.subheadline.bold()).foregroundColor(.white)
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(pink).clipShape(Capsule())
                            }
                        } else {
                            HStack(spacing: 12) {
                                friendRow(f)
                                Spacer()
                                Text("等对方同意").font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    NavigationLink { AddFriendPage(device: device) } label: {
                        Label("加好友", systemImage: "person.badge.plus")
                    }
                } header: { Text("好友") }
                Section {
                    ForEach(device.groups) { g in
                        NavigationLink { GroupChatPage(device: device, group: g) } label: {
                            HStack(spacing: 12) {
                                ZStack { Circle().fill(Color(red: 0.35, green: 0.65, blue: 0.95)).frame(width: 44, height: 44)
                                    Image(systemName: "person.3.fill").foregroundColor(.white) }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.name).font(.headline)
                                    Text(g.members.map { $0.name }.joined(separator: "、"))
                                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                }
                            }.padding(.vertical, 2)
                        }
                    }
                    NavigationLink { CreateGroupPage(device: device) } label: {
                        Label("建朋友群组", systemImage: "person.3")
                    }
                } header: { Text("朋友群组（同一张地图看全部好友）") }
            }
            .navigationTitle("聊天")
            .refreshable { await device.refreshMe() }
        }
    }
    func friendRow(_ f: FriendInfo) -> some View {
        HStack(spacing: 12) {
            ZStack { Circle().fill(Color(red: 0.45, green: 0.85, blue: 0.55)).frame(width: 44, height: 44)
                Text(String(f.name.prefix(1))).font(.headline.bold()).foregroundColor(.white) }
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.headline)
                if let place = f.presence?.place {
                    Text(place).font(.caption).foregroundColor(.secondary)
                }
            }
        }.padding(.vertical, 2)
    }
}

struct ChatPage: View {
    @ObservedObject var device: DeviceState
    let otherId: Int
    let otherName: String
    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var showStickers = false
    @State private var voiceMode = false
    @StateObject private var voiceRecorder = ChatVoiceRecorder()
    @State private var pickerItem: PhotosPickerItem? = nil
    let stickers = ["❤️", "🥰", "😘", "🤗", "😂", "🥺", "😴", "👍", "🎉", "🌙", "☀️", "🍚"]
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if messages.isEmpty {
                            EmptyState(icon: "bubble.left", text: "暂无消息，发第一条吧")
                        }
                        ForEach(messages) { m in
                            HStack {
                                if m.fromId == device.account?.id { Spacer() }
                                MessageContentView(device: device, recorder: voiceRecorder,
                                    id: m.id, mine: m.fromId == device.account?.id,
                                    text: m.text, kind: m.kind, seconds: m.seconds,
                                    audio: m.audio, transcript: m.transcript,
                                    readAt: m.readAt, recalled: m.recalled,
                                    burnSeconds: m.burnSeconds, at: m.at) {
                                    Task {
                                        if await device.recallMessage(id: m.id) {
                                            messages = await device.fetchMessages(withId: otherId)
                                        }
                                    }
                                }
                                if m.fromId != device.account?.id { Spacer() }
                            }.id(m.id)
                        }
                    }.padding(16)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            if showStickers {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                    ForEach(stickers, id: \.self) { sticker in
                        Button(sticker) {
                            showStickers = false
                            Task {
                                if await device.sendMessage(toId: otherId, text: "[贴图]" + sticker) {
                                    messages = await device.fetchMessages(withId: otherId)
                                }
                            }
                        }.font(.system(size: 36))
                    }
                }.padding(12)
            }
            HStack(spacing: 10) {
                Button { voiceMode.toggle(); showStickers = false } label: {
                    Image(systemName: voiceMode ? "keyboard" : "mic.circle")
                        .font(.title2).foregroundColor(pink)
                }
                if voiceMode {
                    HoldToTalkBar(recorder: voiceRecorder) { base64, secs, transcript in
                        Task {
                            if await device.sendVoice(toId: otherId, audioBase64: base64, seconds: secs, transcript: transcript) {
                                messages = await device.fetchMessages(withId: otherId)
                            }
                        }
                    }
                } else {
                Button { showStickers.toggle() } label: {
                    Image(systemName: "face.smiling").font(.title2).foregroundColor(pink)
                }
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "photo").font(.title2).foregroundColor(pink)
                }
                Button {
                    device.burnOn.toggle()
                    UserDefaults.standard.set(device.burnOn, forKey: "burnOn")
                } label: {
                    Image(systemName: "flame.fill").font(.title2)
                        .foregroundColor(device.burnOn ? .orange : .gray)
                }
                TextField("发消息给\(otherName)", text: $draft)
                    .textFieldStyle(.roundedBorder)
                Button("发送") { send() }
                    .font(.headline).foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .background(pink).clipShape(Capsule())
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }.padding(12)
        }
        .background(
            ZStack {
                pageBg
                if let bg = device.chatBackground {
                    Image(uiImage: bg).resizable().scaledToFill().opacity(0.4)
                }
            }.ignoresSafeArea())
        .navigationTitle(otherName)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let base64 = compressedImageBase64(data),
                   await device.sendImage(toId: otherId, base64: base64) {
                    messages = await device.fetchMessages(withId: otherId)
                }
                pickerItem = nil
            }
        }
        .task {
            var firstLoad = true
            while !Task.isCancelled {
                let fresh = await device.fetchMessages(withId: otherId)
                if !firstLoad, fresh.count > messages.count,
                   fresh.last?.fromId != device.account?.id {
                    device.playNotifySound()
                }
                firstLoad = false
                messages = fresh
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
    func send() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        draft = ""
        Task {
            if await device.sendMessage(toId: otherId, text: text) {
                messages = await device.fetchMessages(withId: otherId)
            }
        }
    }
}

struct AccountPage: View {
    @ObservedObject var device: DeviceState
    @State private var mode = "注册"
    @State private var name = ""
    @State private var code = ""
    @State private var password = ""
    @State private var errorText: String? = nil
    @State private var busy = false
    var body: some View {
        Form {
            if let account = device.account {
                Section("我的账号") {
                    HStack { Text("名字"); Spacer(); Text(account.name).foregroundColor(.secondary) }
                    HStack {
                        Text("我的佘号"); Spacer()
                        Text(account.code).font(.headline).foregroundColor(pink)
                    }
                }
                Section {
                    Button("退出登录", role: .destructive) { device.logout() }
                }
            } else {
                Section {
                    Picker("方式", selection: $mode) {
                        Text("注册").tag("注册")
                        Text("登录").tag("登录")
                    }.pickerStyle(.segmented)
                }
                Section(mode == "注册" ? "注册新账号" : "登录已有账号") {
                    if mode == "注册" {
                        TextField("你的名字", text: $name)
                    } else {
                        TextField("佘号", text: $code).keyboardType(.numberPad)
                            .textInputAutocapitalization(.characters)
                    }
                    SecureField("密码（至少 4 位）", text: $password)
                }
                Section {
                    Button(busy ? "处理中" : mode) { submit() }
                        .font(.headline).disabled(busy)
                    if let errorText = errorText {
                        Text(errorText).foregroundColor(.red).font(.subheadline)
                    }
                }
            }
        }
        .navigationTitle("账号")
        .navigationBarTitleDisplayMode(.inline)
    }
    func submit() {
        busy = true; errorText = nil
        Task {
            let err: String?
            if mode == "注册" {
                err = await device.register(name: name.trimmingCharacters(in: .whitespaces),
                                            password: password)
            } else {
                err = await device.login(code: code.trimmingCharacters(in: .whitespaces),
                                         password: password)
            }
            await MainActor.run { busy = false; errorText = err }
        }
    }
}

struct BindPage: View {
    @ObservedObject var device: DeviceState
    var body: some View {
        List {
            if device.account == nil {
                Section {
                    NavigationLink { AccountPage(device: device) } label: {
                        Label("先注册 / 登录账号", systemImage: "person.crop.circle.badge.plus")
                            .font(.headline)
                    }
                }
            } else if let partner = device.partner {
                Section("已绑定") {
                    HStack(spacing: 12) {
                        ZStack { Circle().fill(pink).frame(width: 52, height: 52)
                            Text(String(partner.name.prefix(1))).font(.headline.bold()).foregroundColor(.white) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("和\(partner.name)绑定中").font(.headline)
                            Text(device.partnerScreenText).font(.caption).foregroundColor(.secondary)
                        }
                    }.padding(.vertical, 4)
                    Button("解除绑定", role: .destructive) {
                        Task { await device.unbindCouple() }
                    }
                }
            } else {
                if !device.couplePending.isEmpty {
                    Section("绑定申请") {
                        ForEach(device.couplePending) { c in
                            HStack(spacing: 12) {
                                ZStack { Circle().fill(Color(red: 0.45, green: 0.85, blue: 0.55)).frame(width: 48, height: 48)
                                    Text(String(c.name.prefix(1))).font(.headline.bold()).foregroundColor(.white) }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.name).font(.headline)
                                    Text(c.incoming ? "想和你绑定情侣" : "已发出，等对方确认")
                                }
                                Spacer()
                                if c.incoming {
                                    Button("同意绑定") { Task { await device.acceptCouple(c.id) } }
                                        .font(.subheadline.bold()).foregroundColor(.white)
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(pink).clipShape(Capsule())
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                Section {
                    let accepted = device.serverFriends.filter { $0.status == "accepted" }
                    if accepted.isEmpty {
                        EmptyState(icon: "person.2.slash",
                                   text: "暂无好友，先加好友，对方同意后从好友里选她绑定情侣")
                    } else {
                        ForEach(accepted) { f in
                            NavigationLink { BindConfirmPage(device: device, friend: f) } label: {
                                HStack(spacing: 12) {
                                    ZStack { Circle().fill(Color(red: 0.45, green: 0.85, blue: 0.55)).frame(width: 48, height: 48)
                                        Text(String(f.name.prefix(1))).font(.headline.bold()).foregroundColor(.white) }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(f.name).font(.headline)
                                        Text("选她绑定情侣").font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "heart.fill").foregroundColor(pink)
                                }.padding(.vertical, 4)
                            }
                        }
                    }
                } header: { Text("已添加好友") }
                Section {
                    NavigationLink { AddFriendPage(device: device) } label: {
                        Label("加好友", systemImage: "person.badge.plus").font(.headline)
                    }
                    if let account = device.account {
                        HStack {
                            Text("我的佘号")
                            Spacer()
                            Text(account.code).font(.headline).foregroundColor(pink)
                        }
                    }
                }
            }
        }
        .background(pageBg)
        .navigationTitle("绑定对方")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await device.refreshMe() }
        .onAppear { Task { await device.refreshMe() } }
    }
}

struct AddFriendPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @State private var code = ""
    @State private var errorText: String? = nil
    @State private var sent = false
    var body: some View {
        Form {
            if device.account == nil {
                Section {
                    NavigationLink { AccountPage(device: device) } label: {
                        Label("先注册 / 登录账号", systemImage: "person.crop.circle.badge.plus")
                    }
                }
            } else {
                Section("好友的佘号") {
                    TextField("填对方的佘号", text: $code).keyboardType(.numberPad)
                        .textInputAutocapitalization(.characters)
                    if let account = device.account {
                    }
                }
                Section {
                    Button(sent ? "已发出，等对方同意" : "添加好友") { submit() }
                        .font(.headline)
                        .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || sent)
                    if let errorText = errorText {
                        Text(errorText).foregroundColor(.red).font(.subheadline)
                    }
                }
            }
        }
        .navigationTitle("加好友")
        .navigationBarTitleDisplayMode(.inline)
    }
    func submit() {
        Task {
            let err = await device.addFriendByCode(
                code.trimmingCharacters(in: .whitespaces).uppercased())
            await MainActor.run {
                if let err = err { errorText = err } else { sent = true; errorText = nil }
            }
        }
    }
}

struct BindConfirmPage: View {
    @ObservedObject var device: DeviceState
    let friend: FriendInfo
    @State private var errorText: String? = nil
    @State private var sent = false
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            HStack(spacing: 10) {
                ZStack { Circle().fill(pink).frame(width: 64, height: 64)
                    Text("我").font(.title3.bold()).foregroundColor(.white) }
                BeatingHeart(size: 28)
                ZStack { Circle().fill(Color(red: 0.45, green: 0.85, blue: 0.55)).frame(width: 64, height: 64)
                    Text(String(friend.name.prefix(1))).font(.title3.bold()).foregroundColor(.white) }
            }
            Text("和\(friend.name)绑定情侣").font(.title2.bold())
            if let errorText = errorText {
                Text(errorText).foregroundColor(.red).font(.subheadline)
            }
            Button(sent ? "已发出，等对方确认" : "发出绑定申请") {
                Task {
                    let err = await device.requestCouple(friend.id)
                    await MainActor.run {
                        if let err = err { errorText = err } else { sent = true }
                    }
                }
            }
            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(sent ? Color.gray : pink).foregroundColor(.white)
            .clipShape(Capsule()).disabled(sent)
            Spacer()
        }
        .padding(24)
        .background(pageBg)
        .navigationTitle("绑定情侣")
        .navigationBarTitleDisplayMode(.inline)
    }
}


// MARK: - Track: today and history from own recorded locations
struct TrackPage: View {
    @ObservedObject var device: DeviceState
    @State private var day = Calendar.current.startOfDay(for: Date())
    var points: [TrackPoint] { device.track(on: day) }
    var isToday: Bool { Calendar.current.isDateInToday(day) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DatePicker("选日期", selection: $day,
                               in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                    if points.count > 1 {
                        Map {
                            MapPolyline(coordinates: points.map {
                                CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
                            }).stroke(pink, lineWidth: 4)
                            if let first = points.first {
                                Annotation("出发", coordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)) {
                                    Circle().fill(Color.green).frame(width: 14, height: 14)
                                        .overlay(Circle().stroke(.white, lineWidth: 3))
                                }
                            }
                            if let last = points.last {
                                Annotation(isToday ? "我" : "最后", coordinate: CLLocationCoordinate2D(latitude: last.lat, longitude: last.lon)) {
                                    Circle().fill(pink).frame(width: 16, height: 16)
                                        .overlay(Circle().stroke(.white, lineWidth: 3))
                                }
                            }
                        }
                        .frame(height: 360).clipShape(RoundedRectangle(cornerRadius: 24))
                    } else {
                        Text(isToday ? "今天轨迹还太少，带着手机走一走就有路线了"
                                     : "这天暂无轨迹记录")
                            .foregroundColor(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                    infoCard(isToday ? "今日路程（本机记录）" : "这天路程（本机记录）",
                             device.trackDistanceText(on: day))
                    Text(isToday ? "今天去过哪" : "这天去过哪").font(.headline)
                    let places = device.visitedPlaces(on: day)
                    Text(places.isEmpty ? "暂无记录" : places.joined(separator: " \u{2192} "))
                        .foregroundColor(.secondary)
                }
                .padding(16)
            }
            .background(pageBg)
            .navigationTitle("轨迹")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Voice messages: record / play / save on this phone.
// Sending needs binding + backend; unbound never pretends a send succeeded.
struct VoiceMemo: Identifiable {
    var id: String { url.lastPathComponent }
    var url: URL
    var date: Date
    var seconds: Int
}

final class VoiceStore: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published var memos: [VoiceMemo] = []
    @Published var recording = false
    @Published var playingID: String? = nil
    @Published var recordSeconds = 0
    @Published var micDenied = false
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?

    var dir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    override init() { super.init(); reload() }
    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? []
        memos = files.filter { $0.pathExtension == "m4a" }.map { url in
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
            let secs = Int(AVURLAsset(url: url).duration.seconds.rounded())
            return VoiceMemo(url: url, date: date, seconds: max(secs, 1))
        }.sorted { $0.date > $1.date }
    }
    func toggleRecord() {
        if recording { stopRecord(); return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !granted { self.micDenied = true; return }
                self.startRecord()
            }
        }
    }
    private func startRecord() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)
        let name = "voice-\(Int(Date().timeIntervalSince1970)).m4a"
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        recorder = try? AVAudioRecorder(url: dir.appendingPathComponent(name), settings: settings)
        recorder?.delegate = self
        guard recorder?.record() == true else { return }
        recording = true
        recordSeconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.recordSeconds += 1
        }
    }
    private func stopRecord() {
        recorder?.stop()
        recorder = nil
        recording = false
        timer?.invalidate(); timer = nil
        reload()
    }
    func togglePlay(_ memo: VoiceMemo) {
        if playingID == memo.id {
            player?.stop(); player = nil; playingID = nil; return
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        player = try? AVAudioPlayer(contentsOf: memo.url)
        player?.delegate = self
        if player?.play() == true { playingID = memo.id }
    }
    func delete(_ memo: VoiceMemo) {
        if playingID == memo.id { player?.stop(); playingID = nil }
        try? FileManager.default.removeItem(at: memo.url)
        reload()
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.playingID = nil }
    }
}

struct VoicePage: View {
    @ObservedObject var device: DeviceState
    @StateObject var store = VoiceStore()
    @State private var showBindPage = false
    var body: some View {
        VStack(spacing: 16) {
            if store.memos.isEmpty {
                Spacer()
                EmptyState(icon: "mic.slash", text: "暂无语音，点下面按钮录一条")
                Spacer()
            } else {
                List {
                    ForEach(store.memos) { memo in
                        HStack(spacing: 12) {
                            Button { store.togglePlay(memo) } label: {
                                Image(systemName: store.playingID == memo.id
                                      ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 36)).foregroundColor(pink)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("语音 \(memo.seconds) 秒").font(.headline)
                                Text(timeText(memo.date)).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("发给对方") { showBindPage = true }
                                .font(.subheadline.bold()).foregroundColor(pink)
                        }.padding(.vertical, 4)
                    }
                    .onDelete { idx in
                        for i in idx { store.delete(store.memos[i]) }
                    }
                }
                .listStyle(.plain)
            }
            Button { store.toggleRecord() } label: {
                Label(store.recording ? "停止录音 \(store.recordSeconds) 秒" : "开始录音",
                      systemImage: store.recording ? "stop.fill" : "mic.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(store.recording ? Color.red : pink)
                    .foregroundColor(.white).clipShape(Capsule())
            }
            if store.micDenied {
                Text("麦克风权限没开，去设置里给佘开麦克风")
                    .font(.caption).foregroundColor(.red)
            }
        }
        .padding(16)
        .background(pageBg)
        .navigationTitle("语音消息")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showBindPage) {
            NavigationStack { BindPage(device: device) }
        }
    }
}

// MARK: - Shared list: local now, syncs to partner after binding
struct ListItem: Identifiable, Codable {
    var id = UUID()
    var text: String
    var kind: String   // 要买 / 要做
    var done: Bool
    var date: Date
}

struct SharedListPage: View {
    @State private var items: [ListItem] = []
    @State private var draft = ""
    @State private var kind = "要买"
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("类型", selection: $kind) {
                    Text("要买").tag("要买")
                    Text("要做").tag("要做")
                }.pickerStyle(.segmented)
                HStack(spacing: 10) {
                    TextField(kind == "要买" ? "要买什么" : "要做什么", text: $draft)
                        .textFieldStyle(.roundedBorder)
                    Button("加上") { add() }
                        .font(.headline).foregroundColor(.white)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(pink).clipShape(Capsule())
                }
                if items.isEmpty {
                    Spacer()
                    EmptyState(icon: "checklist", text: "清单是空的，加上第一件吧")
                    Spacer()
                } else {
                    List {
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                Button { toggle(item) } label: {
                                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                        .font(.title3).foregroundColor(item.done ? pink : .gray)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.text)
                                        .strikethrough(item.done)
                                        .foregroundColor(item.done ? .secondary : .primary)
                                    Text(item.kind).font(.caption).foregroundColor(.secondary)
                                }
                            }.padding(.vertical, 2)
                        }
                        .onDelete { idx in
                            items.remove(atOffsets: idx)
                            save()
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .padding(16)
            .background(pageBg)
            .navigationTitle("共享清单")
            .onAppear { load() }
        }
    }
    func add() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        items.insert(ListItem(text: text, kind: kind, done: false, date: Date()), at: 0)
        draft = ""
        save()
    }
    func toggle(_ item: ListItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i].done.toggle()
            save()
        }
    }
    func load() {
        if let data = UserDefaults.standard.data(forKey: "sharedList"),
           let decoded = try? JSONDecoder().decode([ListItem].self, from: data) {
            items = decoded
        }
    }
    func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: "sharedList")
        }
    }
}

// MARK: - Find partner phone: needs binding + backend push.
// Unbound UI says so; this entry point is where the push call goes once bound.
enum FindPhone {
    static func requestRingPartner() -> Bool {
        // No binding/backend yet: return false so UI never claims partner phone rang.
        return false
    }
}

// MARK: - ECG heartbeat line animation (bound couple header)
struct ECGLine: View {
    @State private var phase: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, mid = h / 2
            Path { p in
                p.move(to: CGPoint(x: 0, y: mid))
                p.addLine(to: CGPoint(x: w * 0.30, y: mid))
                p.addLine(to: CGPoint(x: w * 0.38, y: mid - h * 0.18))
                p.addLine(to: CGPoint(x: w * 0.46, y: mid))
                p.addLine(to: CGPoint(x: w * 0.52, y: mid + h * 0.28))
                p.addLine(to: CGPoint(x: w * 0.58, y: mid - h * 0.48))
                p.addLine(to: CGPoint(x: w * 0.64, y: mid + h * 0.12))
                p.addLine(to: CGPoint(x: w * 0.70, y: mid))
                p.addLine(to: CGPoint(x: w, y: mid))
            }
            .trim(from: 0, to: phase)
            .stroke(LinearGradient(colors: [pink, Color(red: 0.45, green: 0.85, blue: 0.55)],
                                   startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .shadow(color: pink.opacity(0.7), radius: 4)
        }
        .onAppear {
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                phase = 1
            }
        }
    }
}

// MARK: - Beating heart (bound couple header)
struct BeatingHeart: View {
    var size: CGFloat = 24
    @State private var beat = false
    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: size))
            .foregroundColor(pink)
            .scaleEffect(beat ? 1.22 : 1.0)
            .shadow(color: pink.opacity(0.55), radius: beat ? 8 : 3)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                    beat = true
                }
            }
    }
}

// MARK: - Settings page: everything that used to pile into the bottom sheet
struct SettingsPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @State private var showAnniversaryPicker = false
    @State private var anniversaryDraft = Date()
    @State private var appBgItem: PhotosPickerItem? = nil
    @State private var chatBgItem: PhotosPickerItem? = nil
    @State private var liveActivityOn = false
    @AppStorage("nightMapOn") private var nightMapOn = true
    var body: some View {
        NavigationStack {
            Form {
                Section("背景与声音") {
                    Picker("通知声音", selection: Binding(
                        get: { device.notifySound },
                        set: { device.notifySound = $0
                               UserDefaults.standard.set($0, forKey: "notifySound")
                               device.playNotifySound() })) {
                        Text("默认").tag("默认")
                        Text("清脆").tag("清脆")
                        Text("柔和").tag("柔和")
                        Text("叮咚").tag("叮咚")
                        Text("警报").tag("警报")
                        Text("静音").tag("静音")
                    }
                    PhotosPicker(selection: $appBgItem, matching: .images) {
                        Label("软件背景图", systemImage: "photo")
                    }
                    if device.appBackground != nil {
                        Button("清除软件背景", role: .destructive) {
                            device.setBackground("app", data: nil)
                        }
                    }
                    PhotosPicker(selection: $chatBgItem, matching: .images) {
                        Label("聊天背景图", systemImage: "photo.on.rectangle")
                    }
                    if device.chatBackground != nil {
                        Button("清除聊天背景", role: .destructive) {
                            device.setBackground("chat", data: nil)
                        }
                    }
                }
                Section("账号") {
                    NavigationLink {
                        AccountPage(device: device)
                    } label: {
                        HStack {
                            Text(device.account == nil ? "注册 / 登录" : "我的账号")
                            Spacer()
                            if let account = device.account {
                                Text("\(account.name) · 佘号 \(account.code)")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                Section("情侣") {
                    NavigationLink("绑定对方") { BindPage(device: device) }
                    Button("纪念日 \(device.anniversaryText)") {
                        anniversaryDraft = device.anniversary ?? Date()
                        showAnniversaryPicker = true
                    }
                    if device.homeCoordinate == nil {
                        Button("设置家的位置（绑定情侣后互看）") { device.setHomeHere() }
                    } else {
                        Button("重设家的位置为当前位置") { device.setHomeHere() }
                        Button("取消家的位置", role: .destructive) { device.clearHome() }
                    }
                    Toggle("附近提醒（相距小于 500 米）", isOn: Binding(
                        get: { device.nearbyAlertOn },
                        set: { device.setNearbyAlert($0) }))
                    Toggle("预计到达", isOn: Binding(
                        get: { device.etaOn },
                        set: { device.setEta($0) }))
                    Toggle("到达提醒（对方到家/公司/学校）", isOn: Binding(
                        get: { device.arrivalAlertOn },
                        set: { device.setArrivalAlert($0) }))
                    Toggle("低电量提醒（对方电量 ≤20%）", isOn: Binding(
                        get: { device.lowBatteryAlertOn },
                        set: { device.setLowBatteryAlert($0) }))
                    if device.companyCoordinate == nil {
                        Button("把这里设为公司") { device.setPlaceHere("company") }
                    } else {
                        Button("重设公司为当前位置") { device.setPlaceHere("company") }
                        Button("取消公司位置", role: .destructive) { device.clearPlace("company") }
                    }
                    if device.schoolCoordinate == nil {
                        Button("把这里设为学校") { device.setPlaceHere("school") }
                    } else {
                        Button("重设学校为当前位置") { device.setPlaceHere("school") }
                        Button("取消学校位置", role: .destructive) { device.clearPlace("school") }
                    }
                }
                Section("阅后即焚") {
                    Toggle("阅后即焚", isOn: Binding(
                        get: { device.burnOn },
                        set: { device.burnOn = $0
                               UserDefaults.standard.set($0, forKey: "burnOn") }))
                    if device.burnOn {
                        Picker("时长", selection: Binding(
                            get: { device.burnSeconds },
                            set: { device.burnSeconds = $0
                                   UserDefaults.standard.set($0, forKey: "burnSeconds") })) {
                            Text("看完删").tag(0)
                            Text("5 秒后删").tag(5)
                            Text("10 秒后删").tag(10)
                            Text("30 秒后删").tag(30)
                            Text("60 秒后删").tag(60)
                        }
                    }
                }
                Section("我的状态牌") {
                    Picker("状态", selection: Binding(
                        get: { device.myStatus },
                        set: { device.setStatus($0) })) {
                        Text("无").tag("无")
                        Text("忙碌").tag("忙碌")
                        Text("睡觉").tag("睡觉")
                        Text("开车中").tag("开车中")
                    }.pickerStyle(.segmented)
                    if device.isDriving {
                    }
                }
                Section("好友与隐身") {
                    let accepted = device.serverFriends.filter { $0.status == "accepted" }
                    if accepted.isEmpty {
                        Text("暂无好友").foregroundColor(.secondary)
                    } else {
                        ForEach(accepted) { f in Text(f.name) }
                    }
                    Picker("我的位置对好友", selection: Binding(
                        get: { device.visibility },
                        set: { device.setVisibility($0) })) {
                        Text("精准位置").tag("精准位置")
                        Text("模糊位置").tag("模糊位置")
                        Text("冻结位置").tag("冻结位置")
                    }.pickerStyle(.segmented)
                    NavigationLink("加好友") { AddFriendPage(device: device) }
                }
                Section("更多") {
                    NavigationLink("共享清单") { SharedListPage() }
                    Toggle("地图夜晚自动变暗", isOn: $nightMapOn)
                    Button(liveActivityOn ? "关闭锁屏实时活动" : "开启锁屏实时活动") {
                        toggleLiveActivity()
                    }
                    NavigationLink("屏幕共享") { BindPage(device: device) }
                    NavigationLink("一起听歌") { BindPage(device: device) }
                }
                Section("我去过哪") {
                    Text(device.visitedPlaces.isEmpty ? "暂无记录"
                         : device.visitedPlaces.joined(separator: " → "))
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: appBgItem) { _, item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run { device.setBackground("app", data: data) }
                    }
                    appBgItem = nil
                }
            }
            .onChange(of: chatBgItem) { _, item in
                guard let item = item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run { device.setBackground("chat", data: data) }
                    }
                    chatBgItem = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showAnniversaryPicker) {
                VStack(spacing: 16) {
                    Text("纪念日").font(.headline)
                    DatePicker("在一起的日子", selection: $anniversaryDraft, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                    Button("保存") {
                        device.setAnniversary(anniversaryDraft)
                        showAnniversaryPicker = false
                    }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(pink).foregroundColor(.white).clipShape(Capsule())
                    if device.anniversary != nil {
                        Button("清除", role: .destructive) {
                            device.setAnniversary(nil)
                            showAnniversaryPicker = false
                        }
                    }
                }.padding(20).presentationDetents([.medium, .large])
            }
        }
    }

}

// MARK: - Friend groups: same map for all friends + group chat
struct CreateGroupPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var selected: Set<Int> = []
    @State private var errorText: String? = nil
    var body: some View {
        Form {
            Section("群组名字") {
                TextField("比如：一家人", text: $name)
            }
            Section("选好友进群") {
                let accepted = device.serverFriends.filter { $0.status == "accepted" }
                if accepted.isEmpty {
                    Text("暂无好友，先加好友").foregroundColor(.secondary)
                }
                ForEach(accepted) { f in
                    Button {
                        if selected.contains(f.id) { selected.remove(f.id) }
                        else { selected.insert(f.id) }
                    } label: {
                        HStack {
                            Text(f.name).foregroundColor(.primary)
                            Spacer()
                            if selected.contains(f.id) {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(pink)
                            }
                        }
                    }
                }
            }
            Section {
                Button("建群") {
                    Task {
                        let err = await device.createGroup(
                            name: name.trimmingCharacters(in: .whitespaces),
                            memberIds: Array(selected))
                        await MainActor.run {
                            if let err = err { errorText = err } else { dismiss() }
                        }
                    }
                }.font(.headline)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || selected.isEmpty)
                if let errorText = errorText {
                    Text(errorText).foregroundColor(.red).font(.subheadline)
                }
            }
        }
        .navigationTitle("建朋友群组")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GroupChatPage: View {
    @ObservedObject var device: DeviceState
    let group: GroupInfo
    @State private var messages: [GroupMessage] = []
    @State private var draft = ""
    @State private var showStickers = false
    @State private var voiceMode = false
    @StateObject private var voiceRecorder = ChatVoiceRecorder()
    @State private var pickerItem: PhotosPickerItem? = nil
    let stickers = ["❤️", "🥰", "😘", "🤗", "😂", "🥺", "😴", "👍", "🎉", "🌙", "☀️", "🍚"]
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    if messages.isEmpty {
                        EmptyState(icon: "person.3", text: "暂无消息，发第一条吧")
                    }
                    ForEach(messages) { m in
                        HStack {
                            if m.fromId == device.account?.id { Spacer() }
                            VStack(alignment: m.fromId == device.account?.id ? .trailing : .leading, spacing: 2) {
                                if m.fromId != device.account?.id {
                                    Text(m.fromName).font(.caption).foregroundColor(.secondary)
                                }
                                MessageContentView(device: device, recorder: voiceRecorder,
                                    id: m.id, mine: m.fromId == device.account?.id,
                                    text: m.text, kind: m.kind, seconds: m.seconds,
                                    audio: m.audio, transcript: m.transcript,
                                    readAt: m.readAt, recalled: m.recalled,
                                    burnSeconds: m.burnSeconds, at: m.at) {
                                    Task {
                                        if await device.recallGroupMessage(id: m.id) {
                                            messages = await device.fetchGroupMessages(groupId: group.id)
                                        }
                                    }
                                }
                            }
                            if m.fromId != device.account?.id { Spacer() }
                        }
                    }
                }.padding(16)
            }
            if showStickers {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                    ForEach(stickers, id: \.self) { sticker in
                        Button(sticker) {
                            showStickers = false
                            Task {
                                if await device.sendGroupMessage(groupId: group.id, text: "[贴图]" + sticker) {
                                    messages = await device.fetchGroupMessages(groupId: group.id)
                                }
                            }
                        }.font(.system(size: 36))
                    }
                }.padding(12)
            }
            HStack(spacing: 10) {
                Button { voiceMode.toggle(); showStickers = false } label: {
                    Image(systemName: voiceMode ? "keyboard" : "mic.circle")
                        .font(.title2).foregroundColor(pink)
                }
                if voiceMode {
                    HoldToTalkBar(recorder: voiceRecorder) { base64, secs, transcript in
                        Task {
                            if await device.sendGroupVoice(groupId: group.id, audioBase64: base64, seconds: secs, transcript: transcript) {
                                messages = await device.fetchGroupMessages(groupId: group.id)
                            }
                        }
                    }
                } else {
                Button { showStickers.toggle() } label: {
                    Image(systemName: "face.smiling").font(.title2).foregroundColor(pink)
                }
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Image(systemName: "photo").font(.title2).foregroundColor(pink)
                }
                Button {
                    device.burnOn.toggle()
                    UserDefaults.standard.set(device.burnOn, forKey: "burnOn")
                } label: {
                    Image(systemName: "flame.fill").font(.title2)
                        .foregroundColor(device.burnOn ? .orange : .gray)
                }
                TextField("发消息到\(group.name)", text: $draft)
                    .textFieldStyle(.roundedBorder)
                Button("发送") {
                    let text = draft.trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty else { return }
                    draft = ""
                    Task {
                        if await device.sendGroupMessage(groupId: group.id, text: text) {
                            messages = await device.fetchGroupMessages(groupId: group.id)
                        }
                    }
                }
                .font(.headline).foregroundColor(.white)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(pink).clipShape(Capsule())
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }.padding(12)
        }
        .background(
            ZStack {
                pageBg
                if let bg = device.chatBackground {
                    Image(uiImage: bg).resizable().scaledToFill().opacity(0.4)
                }
            }.ignoresSafeArea())
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let base64 = compressedImageBase64(data),
                   await device.sendGroupImage(groupId: group.id, base64: base64) {
                    messages = await device.fetchGroupMessages(groupId: group.id)
                }
                pickerItem = nil
            }
        }
        .task {
            while !Task.isCancelled {
                messages = await device.fetchGroupMessages(groupId: group.id)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}

// MARK: - Partner profile card (tap partner avatar)
struct PartnerCardPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @State private var common: [ServerUser] = []
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let partner = device.partner {
                        let pp = partner.presence
                        ZStack {
                            Circle().fill(Color(red: 0.45, green: 0.85, blue: 0.55))
                                .frame(width: 120, height: 120)
                                .overlay(Circle().stroke(
                                    LinearGradient(colors: device.coupleFrameColors,
                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                    lineWidth: CGFloat(3 + device.coupleLevel)))
                                .shadow(color: pink.opacity(0.35), radius: 12, y: 4)
                            Text(String(partner.name.prefix(1)))
                                .font(.system(size: 52, weight: .bold)).foregroundColor(.white)
                        }
                        Text(partner.name).font(.title.bold())
                        Text("情侣 Lv.\(device.coupleLevel) \(device.coupleLevelTitle) · 绑定第\(device.coupleDays)天")
                            .font(.headline).foregroundColor(pink)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(pink.opacity(0.12)).clipShape(Capsule())
                        Text(device.partnerScreenText).font(.headline).foregroundColor(pink)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            infoCard("相距", device.partnerDistanceText ?? "暂无")
                            infoCard("最后在线", device.partnerLastOnlineText)
                            infoCard("电量", (pp?.battery.map { "\($0)%" } ?? "暂无")
                                     + ((pp?.charging ?? false) ? " · 充电中" : ""))
                            infoCard("在哪", pp?.place ?? "暂无")
                            infoCard("步数", pp?.steps.map { "\($0) 步" } ?? "暂无")
                            infoCard("网络", pp?.network ?? "暂无")
                            infoCard("到家离家", device.partnerHomeText)
                            infoCard("状态", pp?.status ?? "暂无")
                            infoCard("手机型号", pp?.deviceModel ?? "暂无")
                            infoCard("她那边几点", device.partnerTimeText)
                            infoCard("她那边日出日落", device.partnerSunText)
                        }
                        if let pp = pp, let lat = pp.lat, let lon = pp.lon {
                            Button {
                                if let url = URL(string: "http://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=d") {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Label("导航到\(partner.name)（苹果地图）",
                                      systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                                    .background(Color(red: 0.45, green: 0.85, blue: 0.55))
                                    .foregroundColor(.white).clipShape(Capsule())
                            }.buttonStyle(PressStyle())
                        }
                        PersonActionButtons(device: device, peerId: partner.id, peerName: partner.name)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("共同好友").font(.headline)
                            Text(common.isEmpty ? "暂无" : common.map { $0.name }.joined(separator: "、"))
                                .foregroundColor(.secondary)
                            Text("共同去过的地方").font(.headline)
                            Text(device.commonPlaces.isEmpty ? "暂无"
                                 : device.commonPlaces.joined(separator: "、"))
                                .foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        NotBoundView(what: "资料卡")
                    }
                }.padding(20)
            }
            .background(pageBg)
            .navigationTitle("对方资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                if let partner = device.partner {
                    common = await device.fetchCommonFriends(withId: partner.id)
                }
            }
        }
    }
}

// MARK: - Distance history chart (real presence history from backend)
struct DistanceHistoryView: View {
    @ObservedObject var device: DeviceState
    @State private var points: [DistancePoint] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("距离历史").font(.headline)
            if points.isEmpty {
                Text("暂无").foregroundColor(.secondary)
            } else {
                let maxMeters = max(points.map { $0.meters }.max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(points.suffix(40))) { pt in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(pink.opacity(0.75))
                            .frame(height: max(6, CGFloat(pt.meters) / CGFloat(maxMeters) * 90))
                            .frame(maxWidth: .infinity)
                    }
                }.frame(height: 96)
                if let last = points.last {
                    Text("最近 \(last.meters < 1000 ? "\(last.meters) 米" : String(format: "%.1f 公里", Double(last.meters) / 1000))")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .padding(16).background(.white).clipShape(RoundedRectangle(cornerRadius: 20))
        .task { points = await device.fetchDistanceHistory() }
    }
}

// MARK: - Watch together: synced video URL, play/pause, position
struct WatchTogetherPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @State private var urlText = ""
    @State private var player: AVPlayer? = nil
    @State private var playing = false
    @State private var lastAppliedAt: Double = 0
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    TextField("视频链接（mp4）", text: $urlText)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                    Button("同步播放") { start(url: urlText, position: 0, play: true, push: true) }
                        .font(.headline).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(pink).clipShape(Capsule())
                        .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let player = player {
                    VideoPlayer(player: player)
                        .frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 20))
                    HStack(spacing: 12) {
                        Button(playing ? "暂停" : "播放") {
                            if playing { player.pause() } else { player.play() }
                            playing.toggle()
                            pushState()
                        }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(pink).foregroundColor(.white).clipShape(Capsule())
                        Button("同步进度") { pushState() }
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(pink.opacity(0.12)).foregroundColor(pink)
                            .clipShape(Capsule())
                    }
                } else {
                    Spacer()
                    EmptyState(icon: "play.rectangle", text: "暂无视频")
                    Spacer()
                }
            }
            .padding(16).background(pageBg)
            .navigationTitle("一起看视频")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { player?.pause(); dismiss() }
                }
            }
            .task {
                while !Task.isCancelled {
                    if let watch = await device.fetchWatch(),
                       let updatedAt = watch.updatedAt, updatedAt > lastAppliedAt,
                       watch.updatedBy != device.account?.id,
                       let url = watch.url, !url.isEmpty {
                        lastAppliedAt = updatedAt
                        urlText = url
                        start(url: url, position: watch.position, play: watch.playing, push: false)
                    }
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                }
            }
        }
    }
    func start(url: String, position: Double, play: Bool, push: Bool) {
        guard let videoURL = URL(string: url.trimmingCharacters(in: .whitespaces)) else { return }
        if player == nil || urlText != url {
            player = AVPlayer(url: videoURL)
        }
        player?.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        if play { player?.play() } else { player?.pause() }
        playing = play
        if push { pushState() }
    }
    func pushState() {
        let position = player?.currentTime().seconds ?? 0
        Task { await device.updateWatch(url: urlText, playing: playing, position: position) }
    }
}

// MARK: - Video call beauty filter (own camera preview, adjustable)
final class BeautyCamera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var image: UIImage? = nil
    @Published var level: Double = 0.5
    private let session = AVCaptureSession()
    private let context = CIContext()
    private let queue = DispatchQueue(label: "beauty")

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self = self, granted else { return }
            self.queue.async {
                self.session.sessionPreset = .medium
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                           for: .video, position: .front),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else { return }
                self.session.addInput(input)
                let output = AVCaptureVideoDataOutput()
                output.setSampleBufferDelegate(self, queue: self.queue)
                if self.session.canAddOutput(output) { self.session.addOutput(output) }
                self.session.startRunning()
            }
        }
    }
    func stop() {
        queue.async { self.session.stopRunning() }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var ci = CIImage(cvPixelBuffer: buffer)
        // Beauty: soft blur blended back + slight brightness/saturation.
        if level > 0.01,
           let blur = CIFilter(name: "CIGaussianBlur",
                               parameters: [kCIInputImageKey: ci,
                                            kCIInputRadiusKey: level * 6])?.outputImage?
               .cropped(to: ci.extent),
           let blend = CIFilter(name: "CIBlendWithAlphaMask",
                                parameters: [kCIInputImageKey: blur,
                                             kCIInputBackgroundImageKey: ci,
                                             kCIInputMaskImageKey: CIImage(color: CIColor(
                                                red: 1, green: 1, blue: 1, alpha: level * 0.55))
                                                .cropped(to: ci.extent)])?.outputImage {
            ci = blend
        }
        if let color = CIFilter(name: "CIColorControls",
                                parameters: [kCIInputImageKey: ci,
                                             kCIInputBrightnessKey: level * 0.06,
                                             kCIInputSaturationKey: 1 + level * 0.15])?.outputImage {
            ci = color
        }
        guard let cg = context.createCGImage(ci, from: ci.extent) else { return }
        let ui = UIImage(cgImage: cg, scale: 1, orientation: .right)
        DispatchQueue.main.async { self.image = ui }
    }
}

struct VideoCallPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) var dismiss
    @StateObject private var camera = BeautyCamera()
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24).fill(Color.black)
                    if let image = camera.image {
                        Image(uiImage: image).resizable().scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "video.slash").font(.largeTitle).foregroundColor(.white)
                            Text("摄像头未开启").foregroundColor(.white)
                        }
                    }
                    VStack {
                        HStack {
                            Spacer()
                            Text(device.partner?.name ?? "")
                                .font(.caption.bold()).foregroundColor(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color.black.opacity(0.45)).clipShape(Capsule())
                        }
                        Spacer()
                    }.padding(14)
                }
                .frame(maxHeight: .infinity)
                .clipped()
                HStack(spacing: 12) {
                    Text("美颜").font(.headline)
                    Slider(value: $camera.level, in: 0...1).tint(pink)
                    Text("\(Int(camera.level * 100))").font(.subheadline.bold())
                        .frame(width: 36)
                }
                Button {
                    camera.stop(); dismiss()
                } label: {
                    Label("挂断", systemImage: "phone.down.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Color.red).foregroundColor(.white).clipShape(Capsule())
                }
            }
            .padding(16).background(pageBg)
            .navigationTitle("视频通话")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { camera.start() }
            .onDisappear { camera.stop() }
        }
    }
}

// MARK: - Lock screen Live Activity (restored)
struct SheActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var place: String
        var battery: Int
        var status: String
    }
}

extension SettingsPage {
    func toggleLiveActivity() {
        if liveActivityOn {
            liveActivityOn = false
            Task {
                for activity in Activity<SheActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        } else {
            let state = SheActivityAttributes.ContentState(
                place: device.placeName,
                battery: device.battery ?? -1,
                status: device.displayStatus)
            do {
                _ = try Activity.request(attributes: SheActivityAttributes(),
                                         content: ActivityContent(state: state, staleDate: nil))
                liveActivityOn = true
            } catch {
                liveActivityOn = false
            }
        }
    }
}

// MARK: - Map character: small person on the map, action by status
struct MapCharacterView: View {
    var initial: String
    var label: String
    var color: Color
    var action: String
    var avatar: AvatarConfig? = nil
    @State private var bob = false
    var badge: (icon: String, color: Color)? {
        switch action {
        case "sleep": return ("moon.zzz.fill", Color(red: 0.55, green: 0.45, blue: 0.95))
        case "car": return ("car.fill", pink)
        case "charge": return ("bolt.fill", Color(red: 0.2, green: 0.75, blue: 0.35))
        case "walk": return ("figure.walk", Color(red: 0.2, green: 0.6, blue: 0.95))
        case "busy": return ("briefcase.fill", Color(red: 0.95, green: 0.6, blue: 0.2))
        default: return nil
        }
    }
    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    if let avatar = avatar {
                        AvatarView(config: avatar, height: 56)
                    } else {
                        ZStack {
                            Circle().fill(color).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                            Text(initial).font(.subheadline.bold()).foregroundColor(.white)
                        }
                        Capsule().fill(color.opacity(0.85)).frame(width: 22, height: 12)
                            .overlay(Capsule().stroke(.white, lineWidth: 2))
                            .offset(y: -4)
                    }
                    if action == "car" {
                        Image(systemName: "car.fill").font(.system(size: 20))
                            .foregroundColor(pink)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.white).clipShape(Capsule()).shadow(radius: 3)
                            .offset(y: -6)
                    }
                }
                if let badge = badge, action != "car" {
                    Image(systemName: badge.icon).font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 20, height: 20)
                        .background(badge.color).clipShape(Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .offset(x: 8, y: -6)
                }
                if action == "sleep" {
                    Text("Zzz").font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 0.55, green: 0.45, blue: 0.95))
                        .offset(x: 22, y: -14)
                }
            }
            .shadow(radius: 4)
            .offset(y: bob ? -3 : 0)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: bob)
            .onAppear { bob = true }
            Text(label).font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                .background(.white).clipShape(Capsule()).shadow(radius: 3)
        }
    }
}

// MARK: - My profile card (tap own avatar on map)
struct MyCardPage: View {
    @ObservedObject var device: DeviceState
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack {
                        Circle().fill(pink).frame(width: 120, height: 120)
                            .overlay(Circle().stroke(.white, lineWidth: 4))
                            .shadow(color: pink.opacity(0.35), radius: 12, y: 4)
                        Text("我").font(.system(size: 52, weight: .bold)).foregroundColor(.white)
                    }
                    Text(device.account?.name ?? "我").font(.title.bold())
                    if device.displayStatus != "无" {
                        Text(device.displayStatus).font(.headline).foregroundColor(pink)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(pink.opacity(0.12)).clipShape(Capsule())
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        infoCard("手机型号", device.deviceModelText)
                        infoCard("电量", (device.battery.map { "\($0)%" } ?? "暂无")
                                 + (device.charging ? " · 充电中" : ""))
                        infoCard("在哪", device.placeName)
                        infoCard("网络", device.network)
                        infoCard("步数", device.stepsToday.map { "\($0) 步" } ?? "暂无")
                        infoCard("睡眠", device.sleepText ?? "暂无")
                        infoCard("日出日落", device.mySunText)
                    }
                }.padding(20)
            }
            .background(pageBg)
            .navigationTitle("我的资料卡")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct CallModeItem: Identifiable { var mode: String; var id: String { mode } }

struct IncomingCallPage: View {
    @ObservedObject var device: DeviceState
    var call: IncomingCall
    @Environment(\.dismiss) private var dismiss
    @State private var accepted = false
    var body: some View {
        if accepted {
            CallPage(device: device, peerId: call.fromId, peerName: call.fromName,
                     video: call.video || call.screen, isCaller: false, screen: call.screen)
        } else {
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(pink).frame(width: 110, height: 110)
                    Text(String(call.fromName.prefix(1))).font(.largeTitle.bold()).foregroundColor(.white)
                }
                Text(call.fromName).font(.title2.bold())
                Text(call.screen ? "邀请你屏幕共享" : call.video ? "邀请你视频通话" : "邀请你语音通话")
                    .foregroundColor(.secondary)
                HStack(spacing: 16) {
                    Button {
                        Task { _ = await device.sendSignal(toId: call.fromId, text: "{\"type\":\"decline\"}") }
                        device.incomingCall = nil; dismiss()
                    } label: {
                        Label("拒绝", systemImage: "phone.down.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Color.red).foregroundColor(.white).clipShape(Capsule())
                    }
                    Button { accepted = true } label: {
                        Label("接听", systemImage: "phone.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Color.green).foregroundColor(.white).clipShape(Capsule())
                    }
                }.padding(.horizontal, 24)
            }.padding(24)
        }
    }
}

struct PersonActionButtons: View {
    @ObservedObject var device: DeviceState
    var peerId: Int
    var peerName: String
    @State private var callMode: String? = nil
    @State private var ringSent = false
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                actionButton("语音通话", "phone.fill") { callMode = "voice" }
                actionButton("视频通话", "video.fill") { callMode = "video" }
            }
            HStack(spacing: 10) {
                actionButton("屏幕共享", "rectangle.on.rectangle") { callMode = "screen" }
                actionButton(ringSent ? "已响铃" : "找对方手机",
                             "bell.and.waves.left.and.right.fill") {
                    Task { if await device.ringPhone(toId: peerId) { ringSent = true } }
                }
            }
        }
        .fullScreenCover(item: Binding(
            get: { callMode.map { CallModeItem(mode: $0) } },
            set: { if $0 == nil { callMode = nil } })) { item in
            CallPage(device: device, peerId: peerId, peerName: peerName,
                     video: item.mode == "video", isCaller: true, screen: item.mode == "screen")
        }
    }
    func actionButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(pink).foregroundColor(.white).clipShape(Capsule())
        }.buttonStyle(PressStyle())
    }
}

struct FriendCardPage: View {
    @ObservedObject var device: DeviceState
    var friend: FriendInfo
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let avatar = AvatarConfig.from(json: friend.presence?.avatar) {
                        AvatarView(config: avatar, height: 150)
                    } else {
                        ZStack {
                            Circle().fill(Color(red: 0.35, green: 0.65, blue: 0.95))
                                .frame(width: 110, height: 110)
                            Text(String(friend.name.prefix(1)))
                                .font(.system(size: 46, weight: .bold)).foregroundColor(.white)
                        }
                    }
                    Text(friend.name).font(.title.bold())
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        infoCard("在哪", friend.presence?.place ?? "暂无")
                        infoCard("电量", friend.presence?.battery.map { "约\($0)%" } ?? "暂无")
                        infoCard("步数", friend.presence?.steps.map { "\($0) 步" } ?? "暂无")
                        infoCard("状态", friend.presence?.status ?? "暂无")
                        infoCard("手机型号", friend.presence?.deviceModel ?? "暂无")
                    }
                    PersonActionButtons(device: device, peerId: friend.id, peerName: friend.name)
                }.padding(20)
            }
            .background(pageBg)
            .navigationTitle("好友资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
