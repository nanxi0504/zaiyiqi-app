import SwiftUI
struct AvatarConfig: Codable, Equatable { var gender = 1; var json: String { "{}" }; static func from(json: String?) -> AvatarConfig? { nil } }
struct AvatarView: View { var config: AvatarConfig; var height: CGFloat = 140; var body: some View { Circle().fill(pink).frame(width: height * 0.6, height: height * 0.6) } }
struct AvatarCreatorPage: View { var device: DeviceState; var body: some View { Text("捏小人") } }
