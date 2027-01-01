import SwiftUI

struct Recommendation: Codable, Identifiable { var id: Int; var name: String; var code: String; var mutual: Int }
struct RecommendationsResponse: Codable { var recommendations: [Recommendation] }
struct NearbyPerson: Codable, Identifiable { var id: Int; var name: String; var code: String; var avatar: String?; var distanceKm: Double }
struct NearbyResponse: Codable { var nearby: [NearbyPerson] }
struct VoiceRoom: Codable, Identifiable {
    var id: Int; var name: String; var visibility: String
    var ownerId: Int; var ownerName: String; var members: Int; var joined: Bool
}
struct RoomsResponse: Codable { var rooms: [VoiceRoom] }
struct RoomMember: Codable, Identifiable { var id: Int; var name: String; var code: String; var avatar: String?; var status: String? }
struct RoomMembersResponse: Codable { var members: [RoomMember] }

extension DeviceState {
    func fetchRecommendations() async -> [Recommendation] {
        (try? await api("/api/recommendations") as RecommendationsResponse)?.recommendations ?? []
    }
    func fetchNearby() async -> [NearbyPerson] {
        (try? await api("/api/nearby") as NearbyResponse)?.nearby ?? []
    }
    func fetchRooms() async -> [VoiceRoom] {
        (try? await api("/api/rooms") as RoomsResponse)?.rooms ?? []
    }
    func createRoom(name: String, visibility: String, password: String) async -> Bool {
        struct R: Decodable { var ok: Bool }
        do { let _: R = try await api("/api/rooms/create", method: "POST",
            body: ["name": name, "visibility": visibility, "password": password]); return true }
        catch { return false }
    }
    func joinRoom(id: Int, password: String = "") async -> String? {
        struct R: Decodable { var ok: Bool }
        do { let _: R = try await api("/api/rooms/join", method: "POST",
            body: ["id": id, "password": password]); return nil }
        catch { return error.localizedDescription }
    }
    func leaveRoom(id: Int) async {
        struct R: Decodable { var ok: Bool }
        let _: R? = try? await api("/api/rooms/leave", method: "POST", body: ["id": id])
    }
    func fetchRoomMembers(id: Int) async -> [RoomMember] {
        (try? await api("/api/rooms/members?id=\(id)") as RoomMembersResponse)?.members ?? []
    }
}

struct DiscoverPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) private var dismiss
    @State private var tab = "附近的人"
    @State private var nearby: [NearbyPerson] = []
    @State private var recs: [Recommendation] = []
    @State private var rooms: [VoiceRoom] = []
    @State private var showCreate = false
    @State private var openRoom: VoiceRoom? = nil
    @State private var passwordRoom: VoiceRoom? = nil
    @State private var password = ""
    @State private var errorText: String? = nil
    @State private var addedCodes: Set<String> = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("附近的人").tag("附近的人")
                    Text("好友推荐").tag("好友推荐")
                    Text("大厅语音").tag("大厅语音")
                }.pickerStyle(.segmented).padding(.horizontal, 16)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if tab == "附近的人" {
                            if nearby.isEmpty { EmptyState(icon: "location", text: "暂无附近的人") }
                            ForEach(nearby) { p in
                                personRow(name: p.name, avatar: p.avatar,
                                          detail: "距你 \(String(format: "%.1f", p.distanceKm)) km",
                                          code: p.code)
                            }
                        } else if tab == "好友推荐" {
                            if recs.isEmpty { EmptyState(icon: "person.2", text: "暂无共同好友推荐") }
                            ForEach(recs) { r in
                                personRow(name: r.name, avatar: nil,
                                          detail: "\(r.mutual) 个共同好友", code: r.code)
                            }
                        } else {
                            Button { showCreate = true } label: {
                                Label("创建语音房间", systemImage: "plus.circle.fill")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                                    .background(pink).foregroundColor(.white).clipShape(Capsule())
                            }
                            if rooms.isEmpty { EmptyState(icon: "mic", text: "暂无房间") }
                            ForEach(rooms) { room in
                                Button {
                                    if room.joined || room.visibility != "password" {
                                        Task {
                                            if let err = await device.joinRoom(id: room.id) {
                                                errorText = err
                                            } else { openRoom = room }
                                        }
                                    } else { passwordRoom = room }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "mic.circle.fill").font(.title)
                                            .foregroundColor(pink)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(room.name).font(.headline).foregroundColor(.primary)
                                            Text("\(room.ownerName) · \(visibilityText(room.visibility)) · \(room.members) 人")
                                                .font(.caption).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundColor(.secondary)
                                    }
                                    .padding(14).background(Color.gray.opacity(0.06))
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                }.buttonStyle(PressStyle())
                            }
                        }
                        if let errorText = errorText {
                            Text(errorText).foregroundColor(.red).font(.subheadline)
                        }
                    }.padding(16)
                }
            }
            .padding(.top, 12).background(pageBg)
            .navigationTitle("发现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .sheet(isPresented: $showCreate) {
                CreateRoomPage(device: device) { Task { rooms = await device.fetchRooms() } }
            }
            .sheet(item: $openRoom) { room in VoiceRoomPage(device: device, room: room) }
            .alert("输入房间密码", isPresented: Binding(
                get: { passwordRoom != nil }, set: { if !$0 { passwordRoom = nil } })) {
                SecureField("密码", text: $password)
                Button("取消", role: .cancel) { passwordRoom = nil }
                Button("进入") {
                    guard let room = passwordRoom else { return }
                    Task {
                        if let err = await device.joinRoom(id: room.id, password: password) {
                            errorText = err
                        } else { openRoom = room }
                        password = ""; passwordRoom = nil
                    }
                }
            }
            .task {
                nearby = await device.fetchNearby()
                recs = await device.fetchRecommendations()
                rooms = await device.fetchRooms()
            }
        }
    }
    func visibilityText(_ v: String) -> String {
        ["private": "私密", "public": "公开", "password": "密码", "friends": "仅好友"][v] ?? v
    }
    func personRow(name: String, avatar: String?, detail: String, code: String) -> some View {
        HStack(spacing: 12) {
            if let config = AvatarConfig.from(json: avatar) {
                AvatarView(config: config, height: 52)
            } else {
                ZStack {
                    Circle().fill(pink).frame(width: 48, height: 48)
                    Text(String(name.prefix(1))).font(.headline.bold()).foregroundColor(.white)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Button(addedCodes.contains(code) ? "已申请" : "加好友") {
                Task {
                    if await device.addFriendByCode(code) == nil { addedCodes.insert(code) }
                }
            }.font(.subheadline.bold()).foregroundColor(pink)
                .disabled(addedCodes.contains(code))
        }
        .padding(12).background(Color.gray.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

struct CreateRoomPage: View {
    @ObservedObject var device: DeviceState
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var visibility = "public"
    @State private var password = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("房间名") { TextField("比如：聊天大厅", text: $name) }
                Section("谁能进") {
                    Picker("类型", selection: $visibility) {
                        Text("公开").tag("public")
                        Text("私密").tag("private")
                        Text("密码").tag("password")
                        Text("仅好友").tag("friends")
                    }.pickerStyle(.segmented)
                    if visibility == "password" {
                        SecureField("房间密码", text: $password)
                    }
                }
                Section {
                    Button("创建房间") {
                        Task {
                            if await device.createRoom(name: name, visibility: visibility,
                                                        password: password) {
                                onDone(); dismiss()
                            }
                        }
                    }.font(.headline).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("创建语音房间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct VoiceRoomPage: View {
    @ObservedObject var device: DeviceState
    var room: VoiceRoom
    @Environment(\.dismiss) private var dismiss
    @State private var members: [RoomMember] = []
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(room.name) · \(members.count) 人").font(.headline)
                    ForEach(members) { m in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                if let config = AvatarConfig.from(json: m.avatar) {
                                    AvatarView(config: config, height: 52)
                                } else {
                                    ZStack {
                                        Circle().fill(pink).frame(width: 48, height: 48)
                                        Text(String(m.name.prefix(1)))
                                            .font(.headline.bold()).foregroundColor(.white)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).font(.headline)
                                    Text(m.id == room.ownerId ? "房主" : (m.status ?? ""))
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            if m.id != device.account?.id {
                                PersonActionButtons(device: device, peerId: m.id, peerName: m.name)
                            }
                        }
                        .padding(12).background(Color.gray.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    Button(role: .destructive) {
                        Task { await device.leaveRoom(id: room.id); dismiss() }
                    } label: {
                        Text("离开房间").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                }.padding(16)
            }
            .background(pageBg)
            .navigationTitle("语音房间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task {
                while !Task.isCancelled {
                    members = await device.fetchRoomMembers(id: room.id)
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
    }
}
