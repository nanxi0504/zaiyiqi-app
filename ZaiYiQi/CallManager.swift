import SwiftUI
import WebRTC
import AVFoundation
import ReplayKit

struct SignalDTO: Codable { var id: Int; var fromId: Int; var text: String; var at: Double }
struct SignalsResponse: Codable { var signals: [SignalDTO] }
struct IncomingCall: Codable, Identifiable {
    var fromId: Int; var fromName: String; var at: Double
    var video: Bool; var screen: Bool
    var id: Double { at }
}

struct RTCVideoView: UIViewRepresentable {
    var track: RTCVideoTrack?
    func makeUIView(context: Context) -> RTCMTLVideoView {
        let v = RTCMTLVideoView(frame: .zero)
        v.videoContentMode = .scaleAspectFill
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ v: RTCMTLVideoView, context: Context) {
        if context.coordinator.track !== track {
            context.coordinator.track?.remove(v)
            track?.add(v)
            context.coordinator.track = track
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var track: RTCVideoTrack? }
}

final class CallManager: NSObject, ObservableObject {
    @Published var status = "连接中"
    @Published var remoteTrack: RTCVideoTrack? = nil
    @Published var localTrack: RTCVideoTrack? = nil
    @Published var ended = false
    @Published var sharingScreen = false
    @Published var quality2K = false

    private let device: DeviceState
    private let peerId: Int
    private let video: Bool
    private let isCaller: Bool
    private var factory: RTCPeerConnectionFactory!
    private var pc: RTCPeerConnection?
    private var cameraCapturer: RTCCameraVideoCapturer?
    private var screenSource: RTCVideoSource?
    private var screenCapturer: RTCVideoCapturer?
    private var pollTimer: Timer?
    private var lastSignalAt: Double = Date().timeIntervalSince1970 * 1000 - 120000
    private var remoteSet = false
    private var pendingIce: [RTCIceCandidate] = []
    private var started = false

    init(device: DeviceState, peerId: Int, video: Bool, isCaller: Bool) {
        self.device = device; self.peerId = peerId
        self.video = video; self.isCaller = isCaller
        super.init()
    }

    private func send(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else { return }
        Task { _ = await device.sendSignal(toId: peerId, text: text) }
    }

    func start(screen: Bool) {
        if started { return }; started = true
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        try? session.setCategory(AVAudioSession.Category.playAndRecord.rawValue,
                                 with: [.allowBluetooth, .defaultToSpeaker])
        try? session.setMode(AVAudioSession.Mode.videoChat.rawValue)
        try? session.setActive(true)
        session.unlockForConfiguration()

        factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory())
        let config = RTCConfiguration()
        config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302",
                                                        "stun:stun1.l.google.com:19302"])]
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        pc = factory.peerConnection(with: config, constraints: constraints, delegate: self)

        let audioSource = factory.audioSource(with: constraints)
        let audioTrack = factory.audioTrack(with: audioSource, trackId: "audio0")
        pc?.add(audioTrack, streamIds: ["stream0"])

        if video || screen {
            let source = factory.videoSource()
            let track = factory.videoTrack(with: source, trackId: "video0")
            localTrack = track
            pc?.add(track, streamIds: ["stream0"])
            if screen {
                screenSource = source
                screenCapturer = RTCVideoCapturer(delegate: source)
            } else {
                let capturer = RTCCameraVideoCapturer(delegate: source)
                cameraCapturer = capturer
                if let cam = RTCCameraVideoCapturer.captureDevices()
                    .first(where: { $0.position == .front }) ?? RTCCameraVideoCapturer.captureDevices().first {
                    let formats = RTCCameraVideoCapturer.supportedFormats(for: cam)
                    let format = formats.min(by: {
                        let a = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                        let b = CMVideoFormatDescriptionGetDimensions($1.formatDescription)
                        return abs(Int(a.width) - 1920) + abs(Int(a.height) - 1080)
                             < abs(Int(b.width) - 1920) + abs(Int(b.height) - 1080)
                    }) ?? formats.last
                    if let format = format { capturer.startCapture(with: cam, format: format, fps: 30) }
                }
            }
        }
        applyQuality()
        if screen { startScreenShare() }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { await self?.poll() }
        }
        if isCaller {
            send(["type": "invite", "video": video, "screen": screen])
            pc?.offer(for: RTCMediaConstraints(
                mandatoryConstraints: ["OfferToReceiveAudio": "true",
                                       "OfferToReceiveVideo": video || screen ? "true" : "false"],
                optionalConstraints: nil)) { [weak self] sdp, _ in
                guard let self = self, let sdp = sdp else { return }
                self.pc?.setLocalDescription(sdp) { _ in
                    self.send(["type": "offer", "sdp": sdp.sdp])
                }
            }
            status = "正在呼叫"
        } else {
            status = "连接中"
            Task { await poll() }
        }
    }

    func setQuality2K(_ on: Bool) {
        quality2K = on
        applyQuality()
    }
    private func applyQuality() {
        guard let pc = pc else { return }
        for sender in pc.senders where sender.track?.kind == "video" {
            let params = sender.parameters
            params.degradationPreference = NSNumber(value: RTCDegradationPreference.maintainResolution.rawValue)
            for enc in params.encodings {
                enc.maxBitrateBps = NSNumber(value: quality2K ? 8_000_000 : 4_000_000)
                enc.scaleResolutionDownBy = NSNumber(value: quality2K ? 1.0 : 1.5)
                enc.maxFramerate = NSNumber(value: 30)
            }
            sender.parameters = params
        }
    }
    func startScreenShare() {
        guard let source = screenSource, let capturer = screenCapturer else { return }
        let recorder = RPScreenRecorder.shared()
        recorder.isMicrophoneEnabled = false
        recorder.startCapture(handler: { sampleBuffer, type, _ in
            guard type == .video,
                  let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let frame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: pb),
                                      rotation: ._0,
                                      timeStampNs: Int64(Date().timeIntervalSince1970 * 1_000_000_000))
            source.capturer(capturer, didCapture: frame)
        }, completionHandler: { [weak self] error in
            DispatchQueue.main.async { self?.sharingScreen = error == nil }
        })
    }
    func stopScreenShare() {
        RPScreenRecorder.shared().stopCapture { [weak self] _ in
            DispatchQueue.main.async { self?.sharingScreen = false }
        }
    }

    private func poll() async {
        let signals = await device.fetchSignals(since: lastSignalAt)
        for sig in signals where sig.fromId == peerId {
            lastSignalAt = max(lastSignalAt, sig.at)
            guard let data = sig.text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String else { continue }
            await MainActor.run { self.handle(type: type, obj: obj) }
        }
    }
    private func handle(type: String, obj: [String: Any]) {
        switch type {
        case "offer":
            guard !isCaller, let sdp = obj["sdp"] as? String else { return }
            pc?.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: sdp)) { [weak self] _ in
                guard let self = self else { return }
                self.remoteSet = true; self.flushIce()
                self.pc?.answer(for: RTCMediaConstraints(
                    mandatoryConstraints: ["OfferToReceiveAudio": "true",
                                           "OfferToReceiveVideo": "true"],
                    optionalConstraints: nil)) { sdp, _ in
                    guard let sdp = sdp else { return }
                    self.pc?.setLocalDescription(sdp) { _ in
                        self.send(["type": "answer", "sdp": sdp.sdp])
                    }
                }
            }
        case "answer":
            guard isCaller, let sdp = obj["sdp"] as? String else { return }
            pc?.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { [weak self] _ in
                self?.remoteSet = true; self?.flushIce()
            }
        case "ice":
            guard let sdp = obj["sdp"] as? String else { return }
            let cand = RTCIceCandidate(sdp: sdp,
                                       sdpMLineIndex: Int32(obj["mLineIndex"] as? Int ?? 0),
                                       sdpMid: obj["mid"] as? String)
            if remoteSet { pc?.add(cand) { _ in } } else { pendingIce.append(cand) }
        case "end", "decline":
            status = type == "decline" ? "对方拒绝了" : "对方挂断了"
            cleanup(sendEnd: false)
            ended = true
        default: break
        }
    }
    private func flushIce() {
        for c in pendingIce { pc?.add(c) { _ in } }
        pendingIce = []
    }
    func hangUp() {
        send(["type": "end"])
        cleanup(sendEnd: false)
        ended = true
    }
    func decline() {
        send(["type": "decline"])
        cleanup(sendEnd: false)
        ended = true
    }
    private func cleanup(sendEnd: Bool) {
        pollTimer?.invalidate(); pollTimer = nil
        cameraCapturer?.stopCapture()
        if sharingScreen { stopScreenShare() }
        pc?.close(); pc = nil
    }
}

extension CallManager: RTCPeerConnectionDelegate {
    func peerConnection(_ pc: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ pc: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        if let track = stream.videoTracks.first {
            DispatchQueue.main.async { self.remoteTrack = track }
        }
    }
    func peerConnection(_ pc: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ pc: RTCPeerConnection) {}
    func peerConnection(_ pc: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        DispatchQueue.main.async {
            switch newState {
            case .connected, .completed: self.status = "通话中"
            case .disconnected: self.status = "连接断开"
            case .failed: self.status = "连接失败，换个网络再试"
            case .checking: self.status = "连接中"
            default: break
            }
        }
    }
    func peerConnection(_ pc: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ pc: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        send(["type": "ice", "sdp": candidate.sdp,
              "mLineIndex": Int(candidate.sdpMLineIndex),
              "mid": candidate.sdpMid ?? ""])
    }
    func peerConnection(_ pc: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ pc: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    func peerConnection(_ pc: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver,
                        streams mediaStreams: [RTCMediaStream]) {
        if let track = rtpReceiver.track as? RTCVideoTrack {
            DispatchQueue.main.async { self.remoteTrack = track }
        }
    }
    func peerConnection(_ pc: RTCPeerConnection, didRemove rtpReceiver: RTCRtpReceiver) {}
}

struct CallPage: View {
    @ObservedObject var device: DeviceState
    var peerId: Int
    var peerName: String
    var video: Bool
    var isCaller: Bool
    var screen: Bool = false
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager: CallManager
    @State private var confirmShare = false

    init(device: DeviceState, peerId: Int, peerName: String,
         video: Bool, isCaller: Bool, screen: Bool = false) {
        self.device = device; self.peerId = peerId; self.peerName = peerName
        self.video = video; self.isCaller = isCaller; self.screen = screen
        _manager = StateObject(wrappedValue: CallManager(
            device: device, peerId: peerId, video: video, isCaller: isCaller))
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if video || screen {
                RTCVideoView(track: manager.remoteTrack).ignoresSafeArea()
                VStack {
                    HStack {
                        Spacer()
                        RTCVideoView(track: manager.localTrack)
                            .frame(width: 110, height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: 2))
                    }
                    Spacer()
                }.padding(16)
            } else {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(pink).frame(width: 110, height: 110)
                        Text(String(peerName.prefix(1))).font(.largeTitle.bold()).foregroundColor(.white)
                    }
                    Text(peerName).font(.title2.bold()).foregroundColor(.white)
                }
            }
            VStack {
                Text(screen ? "屏幕共享" : (video ? "视频通话" : "语音通话"))
                    .font(.headline.bold()).foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.black.opacity(0.45)).clipShape(Capsule())
                Text(manager.status).foregroundColor(.white).font(.subheadline)
                    .padding(.top, 6)
                Spacer()
                if screen {
                    HStack(spacing: 10) {
                        ForEach([false, true], id: \.self) { is2K in
                            Button { manager.setQuality2K(is2K) } label: {
                                Text(is2K ? "2K超清" : "1080p高清").font(.subheadline.bold())
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(manager.quality2K == is2K ? pink : Color.black.opacity(0.45))
                                    .foregroundColor(.white).clipShape(Capsule())
                            }
                        }
                    }.padding(.bottom, 12)
                }
                if screen && !manager.sharingScreen {
                    Button { confirmShare = true } label: {
                        Label("开始共享屏幕", systemImage: "rectangle.on.rectangle")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(pink).foregroundColor(.white).clipShape(Capsule())
                    }.padding(.horizontal, 24).padding(.bottom, 12)
                }
                Button {
                    manager.hangUp(); dismiss()
                } label: {
                    Label("挂断", systemImage: "phone.down.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Color.red).foregroundColor(.white).clipShape(Capsule())
                }.padding(.horizontal, 24).padding(.bottom, 28)
            }.padding(.top, 18)
        }
        .alert("共享你的屏幕？", isPresented: $confirmShare) {
            Button("取消", role: .cancel) {}
            Button("同意共享") { manager.startScreenShare() }
        } message: {
            Text("对方会看到你在这个软件里的画面，每次都要你同意。")
        }
        .onAppear {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            if video { AVCaptureDevice.requestAccess(for: .video) { _ in } }
            manager.start(screen: false)
            if screen { confirmShare = true }
        }
        .onChange(of: manager.ended) { _, ended in
            if ended { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { dismiss() } }
        }
    }
}

struct CallPickerPage: View {
    @ObservedObject var device: DeviceState
    var mode: String  // voice / video / screen
    @Environment(\.dismiss) private var dismiss
    @State private var calling: (id: Int, name: String)? = nil
    var candidates: [(id: Int, name: String, isPartner: Bool)] {
        var list: [(Int, String, Bool)] = []
        if let partner = device.partner { list.append((partner.id, partner.name, true)) }
        for f in device.serverFriends where f.status == "accepted" && f.id != device.partner?.id {
            list.append((f.id, f.name, false))
        }
        return list
    }
    var title: String { mode == "video" ? "视频通话" : mode == "screen" ? "屏幕共享" : "语音通话" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if candidates.isEmpty { EmptyState(icon: "person.2", text: "暂无好友") }
                    ForEach(candidates, id: \.id) { c in
                        Button { calling = (c.id, c.name) } label: {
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
                                Image(systemName: mode == "video" ? "video.fill"
                                      : mode == "screen" ? "rectangle.on.rectangle" : "phone.fill")
                                    .foregroundColor(pink).font(.title3)
                            }
                            .padding(14).background(Color.gray.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(PressStyle())
                    }
                }.padding(16)
            }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .fullScreenCover(item: Binding(
                get: { calling.map { CallTarget(id: $0.id, name: $0.name) } },
                set: { if $0 == nil { calling = nil } })) { t in
                CallPage(device: device, peerId: t.id, peerName: t.name,
                         video: mode == "video", isCaller: true, screen: mode == "screen")
            }
        }
    }
}
struct CallTarget: Identifiable { var id: Int; var name: String }
