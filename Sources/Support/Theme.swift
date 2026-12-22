import SwiftUI

/// 站点主题：背景（跟随后台配置 图片/渐变/预设）+ 通用玻璃卡片与渐变按钮
enum Theme {
    // MARK: - 背景预设（与服务端 theme.js 的 BG_PRESETS 对齐）

    static let presets: [String: [Color]] = [
        "aurora":   [Color(red: 0.043, green: 0.055, blue: 0.153),
                     Color(red: 0.43, green: 0.49, blue: 1.0).opacity(0.24)],
        "galaxy":   [Color(red: 0.063, green: 0.039, blue: 0.141),
                     Color(red: 0.71, green: 0.31, blue: 1.0).opacity(0.26)],
        "sunset":   [Color(red: 0.086, green: 0.051, blue: 0.141),
                     Color(red: 1.0, green: 0.55, blue: 0.35).opacity(0.24)],
        "ocean":    [Color(red: 0.024, green: 0.078, blue: 0.149),
                     Color(red: 0.16, green: 0.71, blue: 0.86).opacity(0.24)],
        "forest":   [Color(red: 0.027, green: 0.086, blue: 0.059),
                     Color(red: 0.24, green: 0.86, blue: 0.59).opacity(0.20)],
        "midnight": [Color(red: 0.039, green: 0.039, blue: 0.055),
                     Color(red: 0.78, green: 0.63, blue: 0.35).opacity(0.14)],
    ]

    /// 根据 site.home_bg 构建全屏背景视图
    /// dark: 登录页深色遮罩白字；light: App 内页浅色遮罩（背景图淡淡地透出来）
    static func background(for site: SiteInfo?, dark: Bool = true) -> some View {
        SiteBackgroundView(bg: site?.homeBg, dark: dark)
    }

    static func lightBackground(for site: SiteInfo?) -> some View {
        SiteBackgroundView(bg: site?.homeBg, dark: false)
    }
}

/// 全屏背景：图片（带遮罩）> 自定义渐变 > 预设 > 兜底渐变
struct SiteBackgroundView: View {
    let bg: HomeBg?
    let dark: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let bg = bg, bg.type == "image",
                   let raw = bg.image?.trimmingCharacters(in: .whitespaces), !raw.isEmpty,
                   let url = AppConfig.resolveAsset(raw) {
                    CachedAsyncImage(url: url, scale: 2) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        presetGradient
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    overlayColor
                } else if let bg = bg, bg.type == "gradient", let g = bg.gradient {
                    GradientCSSBridge(css: g)
                        .overlay(overlayColor)
                } else {
                    presetGradient.overlay(overlayColor)
                }
            }
            .ignoresSafeArea()
        }
    }

    private var overlayColor: Color {
        dark ? Color(red: 0.043, green: 0.055, blue: 0.106).opacity(0.58)
             : Color.white.opacity(0.80)
    }

    private var presetGradient: some View {
        let key = bg?.type == "preset" ? (bg?.preset ?? "aurora") : "aurora"
        let pair = Theme.presets[key] ?? Theme.presets["galaxy"]!
        return ZStack {
            pair[0]
            RadialGradient(colors: [pair[1], .clear],
                           center: UnitPoint(x: 0.35, y: 0.18),
                           startRadius: 10, endRadius: 520)
            RadialGradient(colors: [Color(red: 0.31, green: 0.24, blue: 0.86).opacity(0.20), .clear],
                           center: UnitPoint(x: 0.5, y: 1.0),
                           startRadius: 10, endRadius: 460)
        }
    }
}

/// 把 Web 后台的 CSS linear-gradient(135deg, #a, #b, #c) 解析成 SwiftUI 渐变（尽力而为）
struct GradientCSSBridge: View {
    let css: String

    private var colors: [Color] {
        var out: [Color] = []
        for range in css.ranges(of: #"#[0-9a-fA-F]{6}"#) {
            let hex = String(css[range])
            var v: UInt64 = 0
            Scanner(string: String(hex.dropFirst())).scanHexInt64(&v)
            out.append(Color(red: Double((v >> 16) & 0xFF) / 255,
                             green: Double((v >> 8) & 0xFF) / 255,
                             blue: Double(v & 0xFF) / 255))
        }
        return out.isEmpty ? [Color(red: 0.43, green: 0.49, blue: 1.0), Color(red: 0.62, green: 0.42, blue: 1.0)] : out
    }

    var body: some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(
                RadialGradient(colors: [.white.opacity(0.10), .clear],
                               center: .topLeading, startRadius: 10, endRadius: 420)
            )
            .ignoresSafeArea()
    }
}

// MARK: - 通用样式组件

extension View {
    /// 深色背景上的毛玻璃卡片
    func glassCard(cornerRadius: CGFloat = 16, opacity: Double = 0.14) -> some View {
        self.background(
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(Color.white.opacity(opacity))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                )
        )
    }
}

/// 主行动按钮：二次元渐变胶囊 + 按压回弹
struct GradientButtonStyle: ButtonStyle {
    var disabled: Bool = false

    static let gradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.62, blue: 0.80),
                 Color(red: 0.72, green: 0.55, blue: 1.0),
                 Color(red: 0.50, green: 0.80, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(Self.gradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .fill(.white.opacity(0.18))
                            .mask(LinearGradient(colors: [.white, .clear],
                                                 startPoint: .top, endPoint: .center))
                    )
                    .opacity(disabled ? 0.45 : 1.0)
                    .shadow(color: Color(red: 1.0, green: 0.62, blue: 0.85).opacity(disabled ? 0 : 0.4),
                            radius: 12, y: 5)
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

/// 通用响应式按键包装：所有可点元素加按压缩放 + 呼吸感
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.93

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
    static var pressableSmall: PressableStyle { PressableStyle(scale: 0.96) }
}

/// 品牌二次元配色（图标/标题点缀用）
extension Color {
    static let brandPrimary = Color(red: 1.0, green: 0.62, blue: 0.80)   // 樱粉
    static let brandSecondary = Color(red: 0.72, green: 0.55, blue: 1.0) // 藤紫
    static let brandCyan = Color(red: 0.50, green: 0.80, blue: 1.0)      // 空青
    static let brandPinkSoft = Color(red: 1.0, green: 0.84, blue: 0.90)
    static let brandGradient = LinearGradient(
        colors: [.brandPrimary, .brandSecondary],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    static let brandGradientFull = LinearGradient(
        colors: [.brandPrimary, .brandSecondary, .brandCyan],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
