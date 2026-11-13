import SwiftUI
import LinkPresentation

struct BrandIcon: View {
    var size: CGFloat = 80
    var body: some View {
        Image(nsImage: NSImage(named: "AppIcon") ?? NSApplication.shared.applicationIconImage)
            .resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct PreferenceGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PrimaryActionStyle: ButtonStyle {
    var minimumWidth: CGFloat = 0
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .frame(minWidth: minimumWidth)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .foregroundStyle(.white)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.78 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

@MainActor
final class SourceIconCache {
    static let shared = SourceIconCache()
    private var icons: [String: NSImage] = [:]
    private var tints: [String: Color] = [:]
    private var missing = Set<String>()
    func icon(for source: CaptureSource) -> NSImage? {
        guard let id = source.bundleID else { return nil }
        if let icon = icons[id] { return icon }
        guard !missing.contains(id) else { return nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            missing.insert(id); return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[id] = icon
        return icon
    }
    func tint(for source: CaptureSource) -> Color {
        let key = source.bundleID ?? source.name
        if let cached = tints[key] { return cached }
        switch source.bundleID {
        case "com.apple.finder": return Color(red: 0.37, green: 0.66, blue: 0.94)
        case "com.jetbrains.goland", "com.microsoft.VSCode": return Color(red: 0, green: 0.60, blue: 0.98)
        default: break
        }
        guard let icon = icon(for: source),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return .gray }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
        NSGraphicsContext.restoreGraphicsState()
        var bins: [Int: (weight: CGFloat, hue: CGFloat, saturation: CGFloat)] = [:]
        for x in 2..<14 { for y in 2..<14 {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                  color.alphaComponent > 0.5, color.saturationComponent > 0.25,
                  color.brightnessComponent > 0.2 else { continue }
            let bucket = Int(color.hueComponent * 12) % 12
            let weight = color.saturationComponent * color.brightnessComponent
            var value = bins[bucket] ?? (0, 0, 0)
            value.weight += weight; value.hue += color.hueComponent * weight
            value.saturation += color.saturationComponent * weight
            bins[bucket] = value
        } }
        let tint: Color
        if let winner = bins.values.max(by: { $0.weight < $1.weight }) {
            tint = Color(hue: Double(winner.hue / winner.weight), saturation: Double(min(0.94, winner.saturation / winner.weight)), brightness: 0.96)
        } else { tint = Color(red: 0.47, green: 0.48, blue: 0.50) }
        tints[key] = tint
        return tint
    }

}

struct PreferenceRow<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 18) {
            Text(title)
            Spacer(minLength: 12)
            content.labelsHidden().fixedSize()
        }.frame(maxWidth: .infinity)
    }
}

/// Requests are opt-in; cache is bounded and never shared with another device.
@MainActor private enum LinkPreviewCache {
    static let metadata: NSCache<NSString, LPLinkMetadata> = {
        let cache = NSCache<NSString, LPLinkMetadata>(); cache.countLimit = 100; return cache
    }()
}

struct LinkPreviewCard: View {
    let text: String
    @State private var metadata: LPLinkMetadata?
    @State private var provider: LPMetadataProvider?
    var body: some View {
        Group {
            if let metadata {
                NativeLinkPreview(metadata: metadata).allowsHitTesting(false)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "link").font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
                    Text(URL(string: text)?.host ?? text).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                    Spacer(minLength: 0)
                }.padding(13).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }.clipped()
            .task(id: text) {
                guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
                if let cached = LinkPreviewCache.metadata.object(forKey: text as NSString) { metadata = cached; return }
                let request = LPMetadataProvider(); request.timeout = 8
                provider = request
                if let result = try? await request.startFetchingMetadata(for: url), !Task.isCancelled {
                    // Do not present video playback controls in clipboard cards.
                    result.remoteVideoURL = nil; result.videoProvider = nil
                    LinkPreviewCache.metadata.setObject(result, forKey: text as NSString)
                    metadata = result
                }
                provider = nil
            }
            .onDisappear { provider?.cancel(); provider = nil }
    }
}

private struct NativeLinkPreview: NSViewRepresentable {
    let metadata: LPLinkMetadata
    func makeNSView(context: Context) -> LPLinkView { LPLinkView(metadata: metadata) }
    func updateNSView(_ view: LPLinkView, context: Context) { view.metadata = metadata }
}

/// Small native illustrations share the reference's layout without shipping its artwork.
struct PasteDestinationIllustration: View {
    var copyOnly = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.orange.opacity(0.8), Color(red: 1, green: 0.72, blue: 0.27)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.6)).frame(width: 42, height: 47).offset(x: 6, y: -2)
            VStack(alignment: .leading, spacing: 3) { ForEach(0..<4) { index in Capsule().fill(.brown.opacity(0.2)).frame(width: index == 3 ? 18 : 28, height: 1) } }.offset(x: 6, y: -6)
            HStack(spacing: 3) { ForEach(0..<4) { _ in RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.35)).frame(width: 18, height: 18) } }.offset(y: 20)
            Image(systemName: copyOnly ? "doc.on.clipboard" : "arrow.up.forward").font(.system(size: 22, weight: .light)).foregroundStyle(.black.opacity(0.8)).offset(x: -27, y: 6)
        }.clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
    }
}

struct PermissionIllustration: View {
    var granted: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.25), .orange, Color(red: 0.83, green: 0.37, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 4) { Circle().fill(.red); Circle().fill(.yellow); Circle().fill(.green) }.frame(width: 32, height: 7).padding(.bottom, 8)
                    Label(L("通知"), systemImage: "bell.badge")
                    Label(L("声音"), systemImage: "speaker.wave.2")
                    Label(L("专注模式"), systemImage: "moon")
                    Label(L("屏幕使用时间"), systemImage: "hourglass")
                    Spacer(minLength: 0)
                    Text(L("隐私与安全性")).foregroundStyle(.white).padding(5).background(.blue, in: RoundedRectangle(cornerRadius: 4))
                }.font(.system(size: 9)).padding(10).frame(width: 112).background(.white.opacity(0.65))
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("辅助功能")).font(.system(size: 11, weight: .semibold))
                    Text(L("允许以下应用控制你的电脑。")).font(.system(size: 8)).foregroundStyle(.secondary)
                    HStack { BrandIcon(size: 26); Text("Paste"); Spacer(); Image(systemName: granted ? "checkmark.circle.fill" : "switch.2").foregroundStyle(.blue).font(.system(size: 20)) }
                        .font(.system(size: 11)).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10)).shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                    HStack { Image(systemName: "terminal"); Text(L("终端")); Spacer() }.font(.system(size: 10)).padding(.horizontal, 8)
                    Spacer(minLength: 0)
                }.padding(12).frame(width: 208).background(.white.opacity(0.88))
            }.frame(height: 174).clipShape(RoundedRectangle(cornerRadius: 10)).offset(y: 20)
        }.frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
    }
}

struct ReadyIllustration: View {
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color(red: 1, green: 0.75, blue: 0.30), .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: 7) {
                    HStack { Circle().fill(.red); Circle().fill(.yellow); Circle().fill(.green); Spacer() }.frame(width: 40, height: 6)
                    Text(L("你的内容，随时找回。")).font(.system(size: 10, weight: .medium))
                    ForEach(0..<3) { _ in Capsule().fill(.gray.opacity(0.18)).frame(height: 2) }
                    Spacer()
                }.padding(12).frame(width: 190, height: 100).background(.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 5)).offset(y: -48)
                HStack(spacing: 7) {
                    ForEach(Array([L("文本"), L("链接"), L("图片"), L("文件")].enumerated()), id: \.offset) { index, label in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(label).font(.system(size: 7, weight: .semibold)).foregroundStyle(.white).padding(4).frame(maxWidth: .infinity, alignment: .leading).background([Color.blue, .green, .orange, .purple][index])
                            Image(systemName: ["text.alignleft", "link", "photo", "doc"][index]).foregroundStyle(.gray).padding(.leading, 6)
                            Spacer()
                        }.frame(width: 63, height: 65).background(.white).clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }.padding(10).frame(maxWidth: .infinity).background(.ultraThinMaterial)
            }.frame(width: 350, height: 210).clipShape(RoundedRectangle(cornerRadius: 8)).padding(5).background(.black, in: RoundedRectangle(cornerRadius: 12))
            UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5).fill(.gray.gradient).frame(width: 390, height: 8)
        }.accessibilityHidden(true)
    }
}

struct SecondaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 24).padding(.vertical, 10)
            .foregroundStyle(.secondary).background(Color.primary.opacity(configuration.isPressed ? 0.10 : 0.06), in: Capsule())
    }
}

/// Set both: Locale alone does not change SwiftUI layout direction in an AppKit host.
extension View {
    func localizedInterface() -> some View {
        environment(\.locale, L10n.locale)
            .environment(\.layoutDirection, L10n.isRTL ? .rightToLeft : .leftToRight)
    }
}
extension String {
    var widthForPanel: CGFloat { (self as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)]).width }
}
