import SwiftUI

extension ClipboardColor {
    var swatch: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

/// Highlight a bounded preview; the original text and rich clipboard representation stay intact.
@MainActor enum CodeHighlight {
    // Scan once so a quoted flag, pipe or comment marker keeps its string color.
    private static let shellToken = try! NSRegularExpression(pattern:
        ##"(?m)^```[^\r\n]*|^(?:[\w.-]+@[\w.-]+(?::[^\s]*)?)?[$%#](?=\s)|\\\r?\n|[\r\n]|#[^\r\n]*|"(?:\\.|[^"\\])*"|'[^']*'|[|&;<>]+|[A-Za-z_]\w*=|[^\s|&;<>"']+"##)

    static func command(_ text: String, size: CGFloat, into result: NSMutableAttributedString) {
        var expectsTool = true, expectsVerb = false
        let source = text as NSString
        for match in shellToken.matches(in: text, range: NSRange(location: 0, length: min(source.length, 16_384))) {
            let token = source.substring(with: match.range)
            let color: NSColor
            if token.hasPrefix("\\") && token.last?.isNewline == true { continue }
            if token.first?.isNewline == true || "|&;".contains(token.first!) {
                expectsTool = true; expectsVerb = false
                color = .systemPink
            } else if token.hasPrefix("#") || token.hasPrefix("```") || (expectsTool && (token.hasSuffix("$") || token.hasSuffix("%") || token.hasSuffix("#"))) {
                color = .secondaryLabelColor
            } else if expectsTool && token.hasSuffix("=") {
                color = .systemPurple
            } else if expectsTool && match.range.location > 0 && source.character(at: match.range.location - 1) == 61 {
                color = .systemGreen
            } else if expectsTool {
                color = .systemBlue
                result.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), range: match.range)
                expectsTool = token == "sudo" || token == "env"
                expectsVerb = !expectsTool
            } else if token.hasPrefix("-") || token.first?.isNumber == true {
                color = .systemOrange
            } else if token.hasPrefix(">") || token.hasPrefix("<") {
                color = .systemPink
            } else {
                defer { expectsVerb = false }
                if token.hasPrefix("\"") || token.hasPrefix("'") { color = .systemGreen }
                else if token.hasPrefix("$") { color = .systemYellow }
                else if token.contains("/") || token.hasPrefix("~") { color = .systemTeal }
                else if expectsVerb { color = .systemPurple }
                else { continue }
            }
            result.addAttribute(.foregroundColor, value: color.blended(withFraction: 0.25, of: .labelColor) ?? color, range: match.range)
        }
    }

    static func attributed(_ text: String, size: CGFloat, shell: Bool = false) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle(); paragraph.baseWritingDirection = .leftToRight; paragraph.alignment = .left
        let result = NSMutableAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
        if shell { command(text, size: size, into: result); return result }
        let patterns: [(String, NSColor)] = [
            (#"\b(?:func|let|var|const|class|struct|enum|import|from|def|return|if|else|for|while|in|async|await|public|private|static|function|export|true|false|null|nil|None|self|SELECT|FROM|WHERE|INSERT|INTO|UPDATE|SET|DELETE|CREATE|TABLE)\b"#, .systemPurple),
            (#"\b[0-9]+(?:\.[0-9]+)?\b"#, .systemOrange),
            (#"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'"#, .systemGreen),
            (#"(?m)//[^\n]*|^\s*#[^\n]*|--[^\n]*"#, .secondaryLabelColor)
        ]
        let length = min(result.length, 16_384)
        for (pattern, color) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: length)) { result.addAttribute(.foregroundColor, value: color.blended(withFraction: 0.25, of: .labelColor) ?? color, range: match.range) }
        }
        return result
    }
}

struct RecognizedTextPreview: View {
    @ObservedObject var state: AppState
    let entry: ClipboardEntry
    let analysis: ContentAnalysis
    @State private var formatted: String?
    @State private var compact: String?
    @State private var showFormatted = false
    var body: some View {
        VStack(spacing: 0) {
            if let color = analysis.color {
                ZStack { TransparencyGrid(); color.swatch }
                    .frame(minHeight: 100, maxHeight: .infinity).accessibilityLabel(L("颜色预览") + " " + color.hex)
                ForEach([("HEX", color.hex), ("RGB", color.rgb), ("HSL", color.hsl)], id: \.0) { format, value in
                    HStack(spacing: 16) {
                        Text(format).font(.caption).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
                        Text(value).font(.system(size: 13, design: .monospaced)).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                        Spacer()
                        Button { state.copyRepresentation(value, of: entry) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless).accessibilityLabel(L("复制色值") + " " + format)
                    }.padding(.horizontal, 20).padding(.vertical, 12)
                }
            } else {
                if analysis.isJSON {
                    HStack {
                        Toggle(L("格式化预览"), isOn: $showFormatted).toggleStyle(.checkbox).disabled(formatted == nil)
                        Spacer()
                        Menu(L("复制 JSON")) {
                            Button(L("复制格式化 JSON")) { if let formatted { state.copyRepresentation(formatted, of: entry) } }.disabled(formatted == nil)
                            Button(L("复制压缩 JSON")) { if let compact { state.copyRepresentation(compact, of: entry) } }.disabled(compact == nil)
                        }.fixedSize()
                    }.padding(14)
                    Divider()
                }
                if let title = analysis.title { Text(title).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8) }
                if analysis.invalidColor { Text(L("色值格式无效，已保留原文。支持 HEX、RGB 和 HSL。")) .font(.callout).foregroundStyle(.secondary).padding(12) }
                if analysis.invalidJSON { Text(L("疑似 JSON，但格式未通过校验。原文保持不变。")) .font(.callout).foregroundStyle(.secondary).padding(12) }
                if let domain = analysis.domain {
                    Label(domain, systemImage: "globe").font(.callout).textSelection(.enabled).environment(\.layoutDirection, .leftToRight).padding(12)
                }
                SelectableTextView(text: showFormatted ? (formatted ?? entry.text) : entry.text,
                                   richTextData: analysis.codeLanguage == nil ? entry.richTextData : nil,
                                   code: analysis.codeLanguage != nil, shell: analysis.command != nil)
            }
        }.help(analysis.codeLanguage == nil ? "" : L("代码语言为本地推测；默认复制原文，识别和预览不会执行代码。"))
        .task(id: entry.fingerprint + String(analysis.isJSON)) {
            showFormatted = false; formatted = nil; compact = nil
            guard analysis.isJSON else { return }
            let text = entry.text
            let values = await Task.detached(priority: .userInitiated) { (ContentAnalyzer.formatJSON(text, pretty: true), ContentAnalyzer.formatJSON(text, pretty: false)) }.value
            guard !Task.isCancelled else { return }; formatted = values.0; compact = values.1
        }
    }
}
