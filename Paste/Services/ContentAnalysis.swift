import Foundation

struct ClipboardColor: Equatable, Sendable {
    let red: Double, green: Double, blue: Double, alpha: Double
    private static func number(_ n: Double) -> String { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), n).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression) }
    var hex: String {
        let bytes = [red, green, blue] + (alpha < 1 ? [alpha] : [])
        return "#" + bytes.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
    var rgb: String {
        let values = [red, green, blue].map { Self.number($0 * 255) }.joined(separator: " ")
        return "rgb(\(values)\(alpha < 1 ? " / " + Self.number(alpha) : ""))"
    }
    var hsl: String {
        let high = max(red, green, blue), low = min(red, green, blue), delta = high - low
        let light = (high + low) / 2
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * light - 1))
        var hue = 0.0
        if delta > 0 {
            if high == red { hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6) }
            else if high == green { hue = (blue - red) / delta + 2 }
            else { hue = (red - green) / delta + 4 }
            hue *= 60; if hue < 0 { hue += 360 }
        }
        return "hsl(\(Self.number(hue)) \(Self.number(saturation * 100))% \(Self.number(light * 100))%\(alpha < 1 ? " / " + Self.number(alpha) : ""))"
    }
    static func parse(_ raw: String) -> Self? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard s.utf8.count <= 128 else { return nil }
        if s.hasPrefix("#") {
            let digits = String(s.dropFirst())
            guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            let expanded = digits.count <= 4 ? digits.map { "\($0)\($0)" }.joined() : digits
            let chars = Array(expanded)
            let bytes = stride(from: 0, to: chars.count, by: 2).map { Double(Int(String(chars[$0...$0+1]), radix: 16)!) / 255 }
            return Self(red: bytes[0], green: bytes[1], blue: bytes[2], alpha: bytes.count == 4 ? bytes[3] : 1)
        }
        guard let open = s.firstIndex(of: "("), s.hasSuffix(")") else { return nil }
        let name = String(s[..<open]); guard ["rgb", "rgba", "hsl", "hsla"].contains(name) else { return nil }
        let body = String(s[s.index(after: open)..<s.index(before: s.endIndex)])
        let comma = body.contains(",")
        if comma && body.contains("/") { return nil }
        let pieces: [String]
        if comma { pieces = body.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
        else {
            let sides = body.components(separatedBy: "/")
            guard sides.count <= 2 else { return nil }
            let components = sides[0].split(whereSeparator: \.isWhitespace).map(String.init)
            guard components.count == 3 else { return nil }
            pieces = components + (sides.count == 2 ? [sides[1].trimmingCharacters(in: .whitespaces)] : [])
        }
        guard pieces.count == 3 || pieces.count == 4 else { return nil }
        func component(_ string: String, scale: Double) -> Double? {
            let percent = string.hasSuffix("%")
            let value = percent ? String(string.dropLast()) : string
            guard ContentAnalyzer.matches(#"^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$"#, value), let n = Double(value), n.isFinite else { return nil }
            let result = n / (percent ? 100 : scale)
            return (0...1).contains(result) ? result : nil
        }
        guard let alpha = pieces.count == 4 ? component(pieces[3], scale: 1) : 1 else { return nil }
        if name.hasPrefix("rgb") {
            if comma && Set(pieces.prefix(3).map { $0.hasSuffix("%") }).count > 1 { return nil }
            guard let r = component(pieces[0], scale: 255), let g = component(pieces[1], scale: 255), let b = component(pieces[2], scale: 255) else { return nil }
            return Self(red: r, green: g, blue: b, alpha: alpha)
        }
        let hueText = pieces[0].hasSuffix("deg") ? String(pieces[0].dropLast(3)) : pieces[0]
        guard ContentAnalyzer.matches(#"^[+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$"#, hueText), let hue = Double(hueText), hue.isFinite,
              pieces[1].hasSuffix("%"), pieces[2].hasSuffix("%"), let sat = component(pieces[1], scale: 1), let light = component(pieces[2], scale: 1) else { return nil }
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let c = (1 - abs(2 * light - 1)) * sat, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = light - c / 2
        let values: [Double]
        switch h { case ..<1: values = [c,x,0]; case ..<2: values = [x,c,0]; case ..<3: values = [0,c,x]; case ..<4: values = [0,x,c]; case ..<5: values = [x,0,c]; default: values = [c,0,x] }
        return Self(red: values[0]+m, green: values[1]+m, blue: values[2]+m, alpha: alpha)
    }
}

struct ContentAnalysis: Equatable, Sendable {
    var color: ClipboardColor?
    var invalidColor = false
    var isJSON = false
    var invalidJSON = false
    var codeLanguage: String?
    var command: String?
    var domain: String?
    var title: String? {
        if color != nil { return L("色值") }
        if isJSON { return "JSON" }
        if let command { return L("命令") + " · " + command }
        if let codeLanguage { return L("代码") + " · " + codeLanguage }
        if invalidColor { return L("疑似色值") }
        return nil
    }
    func matches(_ kind: String, entry: ClipboardEntry) -> Bool {
        switch kind { case "color": color != nil; case "code": codeLanguage != nil; case "json": isJSON; default: ContentKind.matchesFilter(kind, entryKind: entry.kind) }
    }
}

enum ContentAnalyzer {
    static let maximumJSONBytes = 131_072
    static func matches(_ pattern: String, _ value: String) -> Bool { value.range(of: pattern, options: .regularExpression) != nil }
    static func analyze(_ entry: ClipboardEntry) -> ContentAnalysis {
        guard entry.kind == .text || entry.kind == .link else { return ContentAnalysis() }
        if entry.kind == .link { return ContentAnalysis(domain: URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
        // Parsing is bounded and runs in the search actor, never during card body evaluation.
        let sample = String(decoding: entry.text.utf8.prefix(16_384), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ContentAnalysis()
        if entry.text.utf8.count <= 128 {
            result.color = ClipboardColor.parse(sample)
            result.invalidColor = result.color == nil && (matches(#"^#[0-9a-fA-F]{1,12}$"#, sample) || matches(#"(?i)^(?:rgb|rgba|hsl|hsla)\([^\n]*\)$"#, sample))
            if result.color != nil || result.invalidColor { return result }
        }
        if entry.text.utf8.count <= maximumJSONBytes, validJSON(entry.text) {
            result.isJSON = true; result.codeLanguage = "JSON"; return result
        }
        if let command = CommandDetector.tool(in: entry.text) {
            result.command = command
            result.codeLanguage = "Shell"
            return result
        }
        result.invalidJSON = entry.text.utf8.count <= maximumJSONBytes && matches(#"^(?:\{\s*"|\[\s*")"#, sample)
        let patterns: [(String, String)] = [
            ("Go", #"(?m)^\s*package\s+\w+\s*$"#),
            ("Swift", #"(?m)^\s*(?:func\s+\w+\s*\([^\n]*\)\s*(?:->[^\n{]+)?\{|(?:struct|class|enum)\s+\w+[^\n{]*\{|import\s+(?:SwiftUI|AppKit|Foundation)\b)"#),
            ("Python", #"(?m)^\s*(?:def\s+\w+\s*\([^\n]*\)\s*(?:->[^\n:]+)?:|class\s+\w+[^\n]*:|from\s+[\w.]+\s+import\s+\w+)"#),
            ("JavaScript / TypeScript", #"(?m)^\s*(?:(?:export\s+)?(?:async\s+)?function\s+\w+\s*\(|(?:const|let|var)\s+\w+\s*=\s*[^\n]+[;{]|(?:const|let)\s+\w+[^\n]*=>|import\s+[^\n]+\s+from\s+['"])"#),
            ("SQL", #"(?is)^\s*(?:SELECT\s+.+\s+FROM\s+\w+|INSERT\s+INTO\s+\w+|UPDATE\s+\w+\s+SET\s+|CREATE\s+TABLE\s+\w+|DELETE\s+FROM\s+\w+)"#),
            ("HTML", #"(?is)^\s*(?:<!doctype\s+html|<([a-z][a-z0-9]*)\b[^>]*>.*</\1\s*>)"#),
            ("CSS", #"(?s)^\s*[.#a-zA-Z][^{\n]*\{\s*[a-zA-Z-]+\s*:\s*[^;{}]+;"#),
            ("Go", #"(?m)^\s*(?:package\s+\w+\s*$|func\s+\w+\([^\n]*\)\s*\{)"#),
            ("Rust", #"(?m)^\s*(?:(?:pub\s+)?fn\s+\w+\s*\(|use\s+\w+::)"#),
            ("Shell", #"(?m)^\s*(?:#!\s*/(?:usr/bin/env\s+|bin/)(?:bash|zsh|sh)\b|(?:curl|git|docker|npm|sudo)\s+[-\w]+[^\n]*(?:--\w+|\s-[a-zA-Z]))"#)
        ]
        if sample.hasPrefix("```"), let line = sample.split(separator: "\n").first {
            let language = line.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
            let names = ["swift":"Swift", "python":"Python", "py":"Python", "js":"JavaScript", "javascript":"JavaScript", "typescript":"TypeScript", "ts":"TypeScript", "sql":"SQL", "sh":"Shell", "bash":"Shell", "html":"HTML", "css":"CSS", "go":"Go", "rust":"Rust", "json":"JSON (Markdown)"]
            result.codeLanguage = names[language]
        }
        if result.codeLanguage == nil { result.codeLanguage = patterns.first { matches($0.1, sample) }?.0 }
        return result
    }
    static func validJSON(_ text: String) -> Bool {
        guard text.utf8.count <= maximumJSONBytes else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{" || trimmed.first == "[" else { return false }
        var depth = 0, quoted = false, escape = false
        var previous: Character?
        for c in trimmed {
            if quoted { if escape { escape = false } else if c == "\\" { escape = true } else if c == "\"" { quoted = false }; continue }
            if c == "\"" { quoted = true }
            if c == "{" || c == "[" { depth += 1; if depth > 64 { return false } }
            if c == "}" || c == "]" { if previous == "," { return false }; depth -= 1; if depth < 0 { return false } }
            if !c.isWhitespace { previous = c }
        }
        guard depth == 0, !quoted else { return false }
        return (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) != nil
    }
    /// Preserve numeric spelling, key order, duplicate keys and string escapes; change whitespace only.
    static func formatJSON(_ text: String, pretty: Bool) -> String? {
        guard validJSON(text) else { return nil }
        var result = "", quoted = false, escape = false, depth = 0
        let chars = Array(text)
        func newline() { result += "\n" + String(repeating: "  ", count: depth) }
        for (index, c) in chars.enumerated() {
            if quoted { result.append(c); if escape { escape = false } else if c == "\\" { escape = true } else if c == "\"" { quoted = false }; continue }
            if c.isWhitespace { continue }
            if c == "\"" { quoted = true; result.append(c); continue }
            if !pretty { result.append(c); continue }
            switch c {
            case "{", "[":
                result.append(c); depth += 1
                let next = chars[(index+1)...].first { !$0.isWhitespace }
                if next != "}" && next != "]" { newline() }
            case "}", "]":
                depth -= 1
                if result.last != "{" && result.last != "[" { newline() }
                result.append(c)
            case ",": result.append(c); newline()
            case ":": result += ": "
            default: result.append(c)
            }
        }
        return result
    }
}

struct SmartRule: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case text, image, link, files, color, code, json, domain
        var title: String {
            switch self { case .text: L("文本"); case .image: L("图片"); case .link: L("链接"); case .files: L("文件"); case .color: L("色值"); case .code: L("代码"); case .json: "JSON"; case .domain: L("网站域名") }
        }
    }
    var kind: Kind = .color
    var domain = ""
    var includesSubdomains = true
    static func normalizedDomain(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard value.utf8.count <= 253, value.contains("."), !value.contains(where: { $0.isWhitespace }),
              let url = URLComponents(string: "https://" + value), url.user == nil, url.password == nil, url.port == nil, url.path.isEmpty, url.query == nil, url.fragment == nil,
              let host = url.url?.host,
              value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) else { return nil }
        return host
    }
    var isValid: Bool { kind != .domain || Self.normalizedDomain(domain) != nil }
    func matches(_ entry: ClipboardEntry, analysis: ContentAnalysis) -> Bool {
        if kind == .domain {
            guard let expected = Self.normalizedDomain(domain), let host = analysis.domain else { return false }
            return host == expected || (includesSubdomains && host.hasSuffix("." + expected))
        }
        return analysis.matches(kind.rawValue, entry: entry)
    }
}
