import SwiftUI
struct AvatarConfig: Codable, Equatable {
    var json: String { "{}" }
    static func from(json: String?) -> AvatarConfig? { json == nil ? nil : AvatarConfig() }
}
struct AvatarView: View { var config: AvatarConfig; var height: CGFloat = 140; var body: some View { Circle().fill(pink).frame(width: height/2, height: height/2) } }
struct AvatarCreatorPage: View { @ObservedObject var device: DeviceState; var body: some View { Text("捏小人") } }
