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
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PrimaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 28).padding(.vertical, 13)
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
            tint = Color(hue: Double(winner.hue / winner.weight), saturation: Double(min(0.85, winner.saturation / winner.weight)), brightness: 0.78)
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
