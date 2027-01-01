import SwiftUI
import AVKit
import Photos

struct SPMedia: Codable, Identifiable {
    var url: String?
    var originalUrl: String?
    var proxyUrl: String?
    var id: String { url ?? originalUrl ?? UUID().uuidString }
    var bestURL: URL? {
        if let u = originalUrl, let url = URL(string: u) { return url }
        if let u = url {
            if u.hasPrefix("/") { return URL(string: "https://nanxi.cc.cd" + u) }
            return URL(string: u)
        }
        return nil
    }
    var displayURL: URL? {
        if let u = url {
            if u.hasPrefix("/") { return URL(string: "https://nanxi.cc.cd" + u) }
            return URL(string: "https://nanxi.cc.cd/api/proxy?url="
                + (u.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? u))
        }
        return bestURL
    }
}
struct SPResult: Codable {
    var ok: Bool?
    var title: String?
    var text: String?
    var author: String?
    var images: [SPMedia]?
    var videos: [SPMedia]?
    var audio: [SPMedia]?
    var error: String?
}

struct ShareParsePage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var email = UserDefaults.standard.string(forKey: "spEmail") ?? ""
    @State private var password = ""
    @State private var code = ""
    @State private var mode = "登录"
    @State private var token = UserDefaults.standard.string(forKey: "spToken")
    @State private var result: SPResult? = nil
    @State private var busy = false
    @State private var errorText: String? = nil
    @State private var savedText: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if token == nil {
                        Picker("", selection: $mode) {
                            Text("登录").tag("登录"); Text("注册").tag("注册")
                        }.pickerStyle(.segmented)
                        TextField("邮箱", text: $email).textFieldStyle(.roundedBorder)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                        SecureField("密码", text: $password).textFieldStyle(.roundedBorder)
                        if mode == "注册" {
                            HStack {
                                TextField("邮箱验证码", text: $code).textFieldStyle(.roundedBorder)
                                    .keyboardType(.numberPad)
                                Button("发验证码") { sendCode() }.font(.subheadline.bold())
                            }
                        }
                        Button(busy ? "处理中" : mode) { auth() }
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(pink).foregroundColor(.white).clipShape(Capsule())
                            .disabled(busy)
                    } else {
                        TextEditor(text: $input)
                            .frame(height: 90).padding(8)
                            .background(Color.gray.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        HStack(spacing: 10) {
                            Button("粘贴") {
                                input = UIPasteboard.general.string ?? ""
                            }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(Color.gray.opacity(0.12)).clipShape(Capsule())
                            Button(busy ? "解析中" : "解析") { parse() }
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(pink).foregroundColor(.white).clipShape(Capsule())
                                .disabled(busy || input.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    if let errorText = errorText {
                        Text(errorText).foregroundColor(.red).font(.subheadline)
                    }
                    if let savedText = savedText {
                        Text(savedText).foregroundColor(.green).font(.subheadline)
                    }
                    if let r = result {
                        if let title = r.title, !title.isEmpty {
                            Text(title).font(.headline)
                        }
                        if let text = r.text, !text.isEmpty {
                            Text(text).font(.subheadline).foregroundColor(.secondary)
                            Button("复制文案") { UIPasteboard.general.string = text }
                                .font(.subheadline.bold()).foregroundColor(pink)
                        }
                        ForEach(r.videos ?? []) { v in
                            if let url = v.displayURL {
                                VideoPlayer(player: AVPlayer(url: url))
                                    .frame(height: 420).clipShape(RoundedRectangle(cornerRadius: 16))
                                ShareLink(item: url) {
                                    Label("下载 / 分享视频", systemImage: "square.and.arrow.down")
                                        .font(.headline)
                                }
                            }
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                                  spacing: 10) {
                            ForEach(r.images ?? []) { img in
                                VStack(spacing: 6) {
                                    AsyncImage(url: img.displayURL) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else { Color.gray.opacity(0.1) }
                                    }
                                    .frame(height: 180).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                    Button("保存原图") { saveImage(img) }
                                        .font(.subheadline.bold()).foregroundColor(pink)
                                }
                            }
                        }
                    }
                }.padding(16)
            }
            .background(pageBg)
            .navigationTitle("分享解析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }

    func request(_ path: String, method: String = "GET",
                 body: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: URL(string: "https://nanxi.cc.cd" + path)!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body = body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw NSError(domain: "sp", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: obj?["error"] as? String ?? "请求失败"])
        }
        return data
    }
    func sendCode() {
        Task {
            do {
                _ = try await request("/api/auth/send-code", method: "POST",
                                      body: ["email": email, "source": "share-parse"])
                savedText = "验证码已发送"
            } catch { errorText = error.localizedDescription }
        }
    }
    func auth() {
        busy = true; errorText = nil
        Task {
            do {
                var body: [String: Any] = ["email": email, "password": password]
                if mode == "注册" { body["code"] = code }
                let data = try await request("/api/auth/" + (mode == "注册" ? "register" : "login"),
                                             method: "POST", body: body)
                let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                guard let t = obj?["token"] as? String else { throw NSError(domain: "sp", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "登录失败"]) }
                token = t
                UserDefaults.standard.set(t, forKey: "spToken")
                UserDefaults.standard.set(email, forKey: "spEmail")
                _ = try? await request("/api/auth/checkin", method: "POST", body: [:])
            } catch { errorText = error.localizedDescription }
            busy = false
        }
    }
    func parse() {
        busy = true; errorText = nil; result = nil
        Task {
            do {
                _ = try? await request("/api/auth/checkin", method: "POST", body: [:])
                let q = input.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? input
                let data = try await request("/api/parse?text=" + q)
                result = try JSONDecoder().decode(SPResult.self, from: data)
                if let err = result?.error { errorText = err }
            } catch {
                errorText = error.localizedDescription
                if error.localizedDescription.contains("登录") {
                    token = nil
                    UserDefaults.standard.removeObject(forKey: "spToken")
                }
            }
            busy = false
        }
    }
    func saveImage(_ img: SPMedia) {
        guard let url = img.bestURL else { return }
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard let image = UIImage(data: data) else { throw NSError(domain: "sp", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "图片下载失败"]) }
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else { return }
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }) { ok, _ in
                        DispatchQueue.main.async { savedText = ok ? "已保存到相册" : "保存失败" }
                    }
                }
            } catch { errorText = error.localizedDescription }
        }
    }
}
