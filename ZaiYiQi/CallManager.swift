import SwiftUI
struct SignalDTO: Codable { var id: Int; var fromId: Int; var text: String; var at: Double }
struct SignalsResponse: Codable { var signals: [SignalDTO] }
struct IncomingCall: Codable, Identifiable { var fromId: Int; var fromName: String; var at: Double; var video: Bool; var screen: Bool; var id: Double { at } }
struct CallPage: View { @ObservedObject var device: DeviceState; var peerId: Int; var peerName: String; var video: Bool; var isCaller: Bool; var screen: Bool = false; var body: some View { Text(peerName) } }
struct CallPickerPage: View { @ObservedObject var device: DeviceState; var mode: String; var body: some View { Text(mode) } }
