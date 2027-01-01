import SwiftUI

struct AvatarConfig: Codable, Equatable {
    var gender = 1        // 0 男 1 女
    var skin = 1
    var faceShape = 0
    var eyes = 0
    var brows = 0
    var nose = 0
    var mouth = 0
    var blush = 1
    var hairStyle = 2
    var hairColor = 0
    var topStyle = 0
    var topColor = 0
    var bottomStyle = 0
    var bottomColor = 1
    var shoesStyle = 0
    var shoesColor = 7
    var hat = 0
    var hatColor = 0
    var glasses = 0
    var earrings = 0
    var bag = 0
    var bagColor = 0

    static let skins: [Color] = [
        Color(red: 1, green: 0.92, blue: 0.84), Color(red: 1, green: 0.85, blue: 0.72),
        Color(red: 0.96, green: 0.76, blue: 0.58), Color(red: 0.85, green: 0.62, blue: 0.42),
        Color(red: 0.65, green: 0.44, blue: 0.28), Color(red: 0.45, green: 0.3, blue: 0.18)]
    static let palette: [Color] = [
        Color(red: 1, green: 0.36, blue: 0.54), Color(red: 0.35, green: 0.65, blue: 0.95),
        Color(red: 0.3, green: 0.8, blue: 0.45), Color(red: 1, green: 0.8, blue: 0.25),
        Color(red: 0.6, green: 0.45, blue: 0.95), Color(red: 1, green: 0.55, blue: 0.3),
        Color(red: 0.15, green: 0.15, blue: 0.18), .white]
    static let hairColors: [Color] = [
        Color(red: 0.12, green: 0.1, blue: 0.1), Color(red: 0.35, green: 0.22, blue: 0.12),
        Color(red: 0.6, green: 0.4, blue: 0.2), Color(red: 0.95, green: 0.8, blue: 0.45),
        Color(red: 0.85, green: 0.3, blue: 0.25), Color(red: 1, green: 0.55, blue: 0.75),
        Color(red: 0.4, green: 0.6, blue: 1), Color(red: 0.85, green: 0.85, blue: 0.88)]
    func color(_ i: Int, from list: [Color]) -> Color {
        list[max(0, min(list.count - 1, i))]
    }
    var json: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
    static func from(json: String?) -> AvatarConfig? {
        guard let json = json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AvatarConfig.self, from: data)
    }
}

struct AvatarView: View {
    var config: AvatarConfig
    var height: CGFloat = 140
    var u: CGFloat { height / 140 }
    var skin: Color { config.color(config.skin, from: AvatarConfig.skins) }
    var hair: Color { config.color(config.hairColor, from: AvatarConfig.hairColors) }
    var top: Color { config.color(config.topColor, from: AvatarConfig.palette) }
    var bottom: Color { config.color(config.bottomColor, from: AvatarConfig.palette) }
    var shoes: Color { config.color(config.shoesColor, from: AvatarConfig.palette) }
    var hatC: Color { config.color(config.hatColor, from: AvatarConfig.palette) }
    var bagC: Color { config.color(config.bagColor, from: AvatarConfig.palette) }
    var faceW: CGFloat { [52, 58, 46, 54][max(0, min(3, config.faceShape))] * u }
    var faceH: CGFloat { [56, 50, 62, 54][max(0, min(3, config.faceShape))] * u }

    var body: some View {
        ZStack {
            // long hair behind body
            if config.hairStyle == 2 || config.hairStyle == 5 {
                RoundedRectangle(cornerRadius: 26 * u).fill(hair)
                    .frame(width: 64 * u, height: 92 * u).offset(y: -18 * u)
            }
            // legs / bottom
            bottomView.offset(y: 44 * u)
            // shoes
            HStack(spacing: 10 * u) {
                shoeView; shoeView
            }.offset(y: 66 * u)
            // arms
            HStack(spacing: 44 * u) {
                Capsule().fill(skin).frame(width: 11 * u, height: 38 * u).rotationEffect(.degrees(12))
                Capsule().fill(skin).frame(width: 11 * u, height: 38 * u).rotationEffect(.degrees(-12))
            }.offset(y: 18 * u)
            // torso / top
            topView.offset(y: 16 * u)
            // bag
            if config.bag > 0 { bagView.offset(x: 34 * u, y: 30 * u) }
            // ears + earrings
            HStack(spacing: faceW - 4 * u) {
                earView; earView
            }.offset(y: -42 * u)
            // face
            Ellipse().fill(skin).frame(width: faceW, height: faceH).offset(y: -44 * u)
            faceFeatures.offset(y: -44 * u)
            // hair front
            hairView.offset(y: -44 * u)
            // hat / glasses
            if config.hat > 0 { hatView.offset(y: -44 * u) }
            if config.glasses > 0 { glassesView.offset(y: -44 * u) }
        }
        .frame(width: 90 * u, height: height)
    }

    var earView: some View {
        ZStack {
            Circle().fill(skin).frame(width: 12 * u, height: 12 * u)
            if config.earrings > 0 {
                Circle().stroke([Color.yellow, Color.gray, pink, Color.cyan][min(3, config.earrings - 1)],
                                lineWidth: 2 * u)
                    .frame(width: 7 * u, height: 7 * u).offset(y: 9 * u)
            }
        }
    }
    var faceFeatures: some View {
        ZStack {
            if config.blush > 0 {
                HStack(spacing: 26 * u) {
                    Ellipse().fill(pink.opacity(config.blush == 1 ? 0.35 : 0.6))
                        .frame(width: 11 * u, height: 6 * u)
                    Ellipse().fill(pink.opacity(config.blush == 1 ? 0.35 : 0.6))
                        .frame(width: 11 * u, height: 6 * u)
                }.offset(y: 8 * u)
            }
            // brows
            HStack(spacing: 14 * u) {
                browView(flip: false); browView(flip: true)
            }.offset(y: -13 * u)
            // eyes
            HStack(spacing: 15 * u) { eyeView; eyeView }.offset(y: -4 * u)
            // nose
            noseView.offset(y: 5 * u)
            // mouth
            mouthView.offset(y: 15 * u)
        }
    }
    func browView(flip: Bool) -> some View {
        Capsule().fill(hair.opacity(0.85))
            .frame(width: [11, 13, 10, 12][min(3, config.brows)] * u,
                   height: [2.5, 3.5, 2, 4][min(3, config.brows)] * u)
            .rotationEffect(.degrees((config.brows == 2 ? 10 : config.brows == 3 ? -8 : 0) * (flip ? -1 : 1)))
    }
    var eyeView: some View {
        ZStack {
            switch config.eyes {
            case 1:
                Capsule().fill(Color.black).frame(width: 9 * u, height: 2.5 * u)
            case 2:
                Circle().fill(Color.black).frame(width: 7 * u, height: 7 * u)
                Circle().fill(.white).frame(width: 2.5 * u, height: 2.5 * u).offset(x: 1.5 * u, y: -1.5 * u)
            case 3:
                Image(systemName: "heart.fill").font(.system(size: 9 * u)).foregroundColor(pink)
            case 4:
                Image(systemName: "star.fill").font(.system(size: 9 * u)).foregroundColor(.orange)
            default:
                Ellipse().fill(Color.black).frame(width: 6 * u, height: 9 * u)
                Circle().fill(.white).frame(width: 2 * u, height: 2 * u).offset(x: 1 * u, y: -2 * u)
            }
        }.frame(width: 11 * u, height: 11 * u)
    }
    var noseView: some View {
        Group {
            switch config.nose {
            case 1: Capsule().fill(skin.opacity(0.6)).frame(width: 3 * u, height: 8 * u)
            case 2: Circle().fill(Color.black.opacity(0.25)).frame(width: 4 * u, height: 4 * u)
            case 3: Image(systemName: "triangle.fill").font(.system(size: 6 * u))
                        .foregroundColor(Color.black.opacity(0.2))
            default: Capsule().fill(Color.black.opacity(0.18)).frame(width: 2.5 * u, height: 6 * u)
            }
        }
    }
    var mouthView: some View {
        Group {
            switch config.mouth {
            case 1:
                Ellipse().fill(Color(red: 0.75, green: 0.25, blue: 0.3))
                    .frame(width: 13 * u, height: 9 * u)
            case 2:
                Capsule().fill(Color(red: 0.8, green: 0.35, blue: 0.4))
                    .frame(width: 10 * u, height: 3 * u)
            case 3:
                Circle().fill(Color(red: 0.75, green: 0.25, blue: 0.3))
                    .frame(width: 7 * u, height: 7 * u)
            case 4:
                Image(systemName: "heart.fill").font(.system(size: 8 * u)).foregroundColor(pink)
            default:
                Capsule().fill(Color(red: 0.85, green: 0.4, blue: 0.45))
                    .frame(width: 12 * u, height: 4 * u)
            }
        }
    }
    var hairView: some View {
        ZStack {
            switch config.hairStyle {
            case 0: // short
                Ellipse().fill(hair).frame(width: faceW + 6 * u, height: 34 * u).offset(y: -20 * u)
            case 1: // buzz
                Ellipse().fill(hair.opacity(0.9)).frame(width: faceW + 2 * u, height: 26 * u).offset(y: -22 * u)
            case 2: // long
                Ellipse().fill(hair).frame(width: faceW + 8 * u, height: 36 * u).offset(y: -19 * u)
            case 3: // bun
                Circle().fill(hair).frame(width: 22 * u, height: 22 * u).offset(y: -38 * u)
                Ellipse().fill(hair).frame(width: faceW + 6 * u, height: 32 * u).offset(y: -20 * u)
            case 4: // ponytail
                Capsule().fill(hair).frame(width: 14 * u, height: 52 * u)
                    .rotationEffect(.degrees(18)).offset(x: 30 * u, y: -8 * u)
                Ellipse().fill(hair).frame(width: faceW + 6 * u, height: 34 * u).offset(y: -20 * u)
            case 5: // wavy long
                Ellipse().fill(hair).frame(width: faceW + 10 * u, height: 38 * u).offset(y: -18 * u)
            case 6: // spiky
                HStack(spacing: 2 * u) {
                    ForEach(0..<5, id: \.self) { _ in
                        Image(systemName: "triangle.fill").font(.system(size: 13 * u)).foregroundColor(hair)
                    }
                }.offset(y: -30 * u)
                Ellipse().fill(hair).frame(width: faceW + 4 * u, height: 26 * u).offset(y: -22 * u)
            default: // bald / none
                EmptyView()
            }
        }
    }
    var hatView: some View {
        ZStack {
            switch config.hat {
            case 1:
                Capsule().fill(hatC).frame(width: 58 * u, height: 10 * u).offset(y: -26 * u)
                Ellipse().fill(hatC).frame(width: 46 * u, height: 28 * u).offset(y: -34 * u)
            case 2:
                Ellipse().fill(hatC).frame(width: 50 * u, height: 26 * u).offset(y: -30 * u)
                Capsule().fill(hatC).frame(width: 34 * u, height: 7 * u).offset(x: 18 * u, y: -24 * u)
            case 3:
                Image(systemName: "crown.fill").font(.system(size: 26 * u))
                    .foregroundColor(.yellow).offset(y: -36 * u)
            case 4:
                HStack(spacing: 6 * u) {
                    Image(systemName: "bowtie").font(.system(size: 16 * u)).foregroundColor(hatC)
                }.offset(x: 20 * u, y: -30 * u)
            default: EmptyView()
            }
        }
    }
    var glassesView: some View {
        let c: Color = [Color.black, pink, Color.blue, Color.brown][min(3, config.glasses - 1)]
        return HStack(spacing: 4 * u) {
            RoundedRectangle(cornerRadius: 5 * u).stroke(c, lineWidth: 2.5 * u)
                .frame(width: 19 * u, height: config.glasses == 4 ? 12 * u : 16 * u)
                .background((config.glasses == 4 ? Color.black.opacity(0.75) : Color.white.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 5 * u)))
            Capsule().fill(c).frame(width: 6 * u, height: 2.5 * u)
            RoundedRectangle(cornerRadius: 5 * u).stroke(c, lineWidth: 2.5 * u)
                .frame(width: 19 * u, height: config.glasses == 4 ? 12 * u : 16 * u)
                .background((config.glasses == 4 ? Color.black.opacity(0.75) : Color.white.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 5 * u)))
        }.offset(y: -4 * u)
    }
    var topView: some View {
        ZStack {
            switch config.topStyle {
            case 1:
                RoundedRectangle(cornerRadius: 12 * u).fill(top).frame(width: 52 * u, height: 42 * u)
                Capsule().fill(.white.opacity(0.85)).frame(width: 30 * u, height: 8 * u).offset(y: -8 * u)
            case 2:
                RoundedRectangle(cornerRadius: 10 * u).fill(top).frame(width: 50 * u, height: 44 * u)
                Image(systemName: "heart.fill").font(.system(size: 16 * u)).foregroundColor(.white)
            case 3:
                RoundedRectangle(cornerRadius: 14 * u).fill(top).frame(width: 54 * u, height: 46 * u)
                Capsule().fill(top.opacity(0.7)).frame(width: 26 * u, height: 12 * u).offset(y: 10 * u)
            case 4:
                RoundedRectangle(cornerRadius: 8 * u).fill(top).frame(width: 48 * u, height: 40 * u)
                VStack(spacing: 5 * u) {
                    ForEach(0..<3, id: \.self) { _ in
                        Capsule().fill(.white.opacity(0.8)).frame(width: 48 * u, height: 4 * u)
                    }
                }
            case 5:
                RoundedRectangle(cornerRadius: 12 * u).fill(top).frame(width: 52 * u, height: 44 * u)
                Image(systemName: "star.fill").font(.system(size: 16 * u)).foregroundColor(.yellow)
            default:
                RoundedRectangle(cornerRadius: 12 * u).fill(top).frame(width: 52 * u, height: 42 * u)
            }
            if config.gender == 1 && config.topStyle == 0 {
                Image(systemName: "bowtie").font(.system(size: 12 * u))
                    .foregroundColor(.white).offset(y: -14 * u)
            }
        }
    }
    var bottomView: some View {
        ZStack {
            switch config.bottomStyle {
            case 1: // skirt
                Image(systemName: "triangle.fill").font(.system(size: 46 * u))
                    .foregroundColor(bottom).rotationEffect(.degrees(180))
            case 2: // shorts
                HStack(spacing: 6 * u) {
                    RoundedRectangle(cornerRadius: 5 * u).fill(bottom).frame(width: 20 * u, height: 24 * u)
                    RoundedRectangle(cornerRadius: 5 * u).fill(bottom).frame(width: 20 * u, height: 24 * u)
                }
                HStack(spacing: 14 * u) {
                    Capsule().fill(skin).frame(width: 11 * u, height: 22 * u)
                    Capsule().fill(skin).frame(width: 11 * u, height: 22 * u)
                }.offset(y: 20 * u)
            case 3: // dress bottom
                Image(systemName: "triangle.fill").font(.system(size: 54 * u))
                    .foregroundColor(bottom).rotationEffect(.degrees(180))
            case 4: // wide pants
                HStack(spacing: 4 * u) {
                    RoundedRectangle(cornerRadius: 6 * u).fill(bottom).frame(width: 24 * u, height: 42 * u)
                    RoundedRectangle(cornerRadius: 6 * u).fill(bottom).frame(width: 24 * u, height: 42 * u)
                }
            default: // pants
                HStack(spacing: 6 * u) {
                    Capsule().fill(bottom).frame(width: 17 * u, height: 42 * u)
                    Capsule().fill(bottom).frame(width: 17 * u, height: 42 * u)
                }
            }
        }
    }
    var shoeView: some View {
        ZStack {
            switch config.shoesStyle {
            case 1:
                RoundedRectangle(cornerRadius: 4 * u).fill(shoes).frame(width: 20 * u, height: 10 * u)
                Capsule().fill(.white).frame(width: 20 * u, height: 3 * u).offset(y: 4 * u)
            case 2:
                RoundedRectangle(cornerRadius: 5 * u).fill(shoes).frame(width: 18 * u, height: 14 * u)
            case 3:
                Ellipse().fill(shoes).frame(width: 20 * u, height: 9 * u)
                Capsule().fill(shoes).frame(width: 4 * u, height: 8 * u).offset(x: -6 * u, y: 6 * u)
            default:
                Capsule().fill(shoes).frame(width: 20 * u, height: 9 * u)
            }
        }
    }
    var bagView: some View {
        ZStack {
            switch config.bag {
            case 1:
                RoundedRectangle(cornerRadius: 6 * u).fill(bagC).frame(width: 24 * u, height: 20 * u)
                Capsule().stroke(bagC, lineWidth: 3 * u).frame(width: 16 * u, height: 12 * u).offset(y: -14 * u)
            case 2:
                RoundedRectangle(cornerRadius: 8 * u).fill(bagC).frame(width: 26 * u, height: 30 * u)
                Capsule().fill(.white.opacity(0.7)).frame(width: 16 * u, height: 6 * u)
            case 3:
                Circle().fill(bagC).frame(width: 24 * u, height: 24 * u)
                Image(systemName: "heart.fill").font(.system(size: 10 * u)).foregroundColor(.white)
            default: EmptyView()
            }
        }
    }
}

struct AvatarCreatorPage: View {
    @ObservedObject var device: DeviceState
    @Environment(\.dismiss) private var dismiss
    @State private var config: AvatarConfig
    @State private var category = 0
    init(device: DeviceState) {
        self.device = device
        _config = State(initialValue: device.avatarConfig)
    }
    struct Cat { var name: String; var options: [String]; var get: (AvatarConfig) -> Int; var set: (inout AvatarConfig, Int) -> Void; var colors: [Color]? = nil }
    var cats: [Cat] { [
        Cat(name: "男女", options: ["男生", "女生"], get: { $0.gender }, set: { $0.gender = $1 }),
        Cat(name: "肤色", options: ["1", "2", "3", "4", "5", "6"], get: { $0.skin }, set: { $0.skin = $1 }, colors: AvatarConfig.skins),
        Cat(name: "脸型", options: ["圆脸", "方脸", "长脸", "瓜子脸"], get: { $0.faceShape }, set: { $0.faceShape = $1 }),
        Cat(name: "眼睛", options: ["大眼", "眯眼", "圆眼", "爱心眼", "星星眼"], get: { $0.eyes }, set: { $0.eyes = $1 }),
        Cat(name: "眉毛", options: ["平眉", "粗眉", "挑眉", "弯眉"], get: { $0.brows }, set: { $0.brows = $1 }),
        Cat(name: "鼻子", options: ["小鼻", "高鼻", "圆鼻", "尖鼻"], get: { $0.nose }, set: { $0.nose = $1 }),
        Cat(name: "嘴巴", options: ["微笑", "大笑", "小嘴", "嘟嘴", "爱心嘴"], get: { $0.mouth }, set: { $0.mouth = $1 }),
        Cat(name: "腮红", options: ["无", "淡", "浓"], get: { $0.blush }, set: { $0.blush = $1 }),
        Cat(name: "发型", options: ["短发", "寸头", "长发", "丸子头", "马尾", "大波浪", "刺头", "光头"],
            get: { $0.hairStyle }, set: { $0.hairStyle = $1 }),
        Cat(name: "发色", options: ["黑", "棕", "栗", "金", "红", "粉", "蓝", "银"],
            get: { $0.hairColor }, set: { $0.hairColor = $1 }, colors: AvatarConfig.hairColors),
        Cat(name: "上衣", options: ["T恤", "衬衫", "爱心衫", "卫衣", "条纹", "星星衫"],
            get: { $0.topStyle }, set: { $0.topStyle = $1 }),
        Cat(name: "上衣颜色", options: ["粉", "蓝", "绿", "黄", "紫", "橙", "黑", "白"],
            get: { $0.topColor }, set: { $0.topColor = $1 }, colors: AvatarConfig.palette),
        Cat(name: "下装", options: ["长裤", "裙子", "短裤", "长裙", "阔腿裤"],
            get: { $0.bottomStyle }, set: { $0.bottomStyle = $1 }),
        Cat(name: "下装颜色", options: ["粉", "蓝", "绿", "黄", "紫", "橙", "黑", "白"],
            get: { $0.bottomColor }, set: { $0.bottomColor = $1 }, colors: AvatarConfig.palette),
        Cat(name: "鞋子", options: ["休闲鞋", "运动鞋", "靴子", "高跟鞋"],
            get: { $0.shoesStyle }, set: { $0.shoesStyle = $1 }),
        Cat(name: "鞋子颜色", options: ["粉", "蓝", "绿", "黄", "紫", "橙", "黑", "白"],
            get: { $0.shoesColor }, set: { $0.shoesColor = $1 }, colors: AvatarConfig.palette),
        Cat(name: "帽子", options: ["无", "圆帽", "鸭舌帽", "皇冠", "蝴蝶结"],
            get: { $0.hat }, set: { $0.hat = $1 }),
        Cat(name: "帽子颜色", options: ["粉", "蓝", "绿", "黄", "紫", "橙", "黑", "白"],
            get: { $0.hatColor }, set: { $0.hatColor = $1 }, colors: AvatarConfig.palette),
        Cat(name: "眼镜", options: ["无", "黑框", "粉框", "蓝框", "墨镜"],
            get: { $0.glasses }, set: { $0.glasses = $1 }),
        Cat(name: "耳环", options: ["无", "金圈", "银圈", "粉圈", "蓝圈"],
            get: { $0.earrings }, set: { $0.earrings = $1 }),
        Cat(name: "包包", options: ["无", "手提包", "双肩包", "爱心包"],
            get: { $0.bag }, set: { $0.bag = $1 }),
        Cat(name: "包包颜色", options: ["粉", "蓝", "绿", "黄", "紫", "橙", "黑", "白"],
            get: { $0.bagColor }, set: { $0.bagColor = $1 }, colors: AvatarConfig.palette),
    ] }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24).fill(mint.opacity(0.6))
                    AvatarView(config: config, height: 230)
                }.frame(height: 260).padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(cats.indices, id: \.self) { i in
                            Button { category = i } label: {
                                Text(cats[i].name).font(.subheadline.bold())
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(category == i ? pink : Color.gray.opacity(0.12))
                                    .foregroundColor(category == i ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }.padding(.horizontal, 16)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 10) {
                        ForEach(cats[category].options.indices, id: \.self) { i in
                            Button {
                                var c = config; cats[category].set(&c, i); config = c
                            } label: {
                                VStack(spacing: 6) {
                                    if let colors = cats[category].colors {
                                        Circle().fill(colors[i]).frame(width: 34, height: 34)
                                            .overlay(Circle().stroke(Color.gray.opacity(0.3), lineWidth: 1))
                                    }
                                    Text(cats[category].options[i]).font(.subheadline.bold())
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(cats[category].get(config) == i
                                            ? pink.opacity(0.15) : Color.gray.opacity(0.06))
                                .overlay(RoundedRectangle(cornerRadius: 16)
                                    .stroke(cats[category].get(config) == i ? pink : Color.clear, lineWidth: 2))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .foregroundColor(.primary)
                            }
                        }
                    }.padding(.horizontal, 16)
                }
                Button {
                    device.saveAvatar(config); dismiss()
                } label: {
                    Text("保存小人").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(pink).foregroundColor(.white).clipShape(Capsule())
                }.padding(.horizontal, 16).padding(.bottom, 12)
            }
            .padding(.top, 12).background(pageBg)
            .navigationTitle("捏小人")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
