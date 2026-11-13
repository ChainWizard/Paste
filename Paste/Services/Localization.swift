import Foundation

/// App-owned strings only. Never pass clipboard content or saved user names here.
enum L10n {
    static let supported = ["en", "zh-Hans", "ja", "ko", "ar"]
    static let language = resolve(Locale.preferredLanguages)
    static let isRTL = language == "ar"
    static let locale = Locale(identifier: language + "_" + (Locale.current.region?.identifier ?? "US"))
    #if SWIFT_PACKAGE
    static let resources = Bundle.module
    #else
    static let resources = Bundle.main
    #endif

    static func resolve(_ preferences: [String]) -> String {
        for preference in preferences {
            let parts = preference.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-").map(String.init)
            guard let base = parts.first else { continue }
            if base == "zh" {
                if parts.contains("hans") { return "zh-Hans" }
                if !parts.contains("hant") && !parts.contains(where: { ["tw", "hk", "mo"].contains($0) }) { return "zh-Hans" }
            } else if supported.contains(base) { return base }
        }
        return "en"
    }

    private static let bundles: [String: Bundle] = Dictionary(uniqueKeysWithValues: supported.compactMap { language in
        guard let path = (resources.path(forResource: language, ofType: "lproj") ?? resources.path(forResource: language.lowercased(), ofType: "lproj")), let bundle = Bundle(path: path) else { return nil }
        return (language, bundle)
    })
    static func bundle(for language: String) -> Bundle? { bundles[language] }
    static func date(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium; formatter.timeStyle = .short
        return formatter.string(from: value)
    }
    static func string(_ key: String, language: String = language) -> String {
        let english = bundle(for: "en")?.localizedString(forKey: key, value: key, table: nil) ?? key
        return bundle(for: language)?.localizedString(forKey: key, value: english, table: nil) ?? english
    }
    static func number(_ value: Int, language: String = language) -> String {
        let formatter = NumberFormatter()
        formatter.locale = language == Self.language ? locale : Locale(identifier: language)
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
    /// Accept localized decimal digits without accepting fractions, exponents or trailing junk.
    static func integer(_ value: String) -> Int? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var ascii = ""
        for character in trimmed {
            guard character.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) }),
                  let digit = character.wholeNumberValue else { return nil }
            ascii += String(digit)
        }
        return Int(ascii)
    }

    enum CountUnit: String, CaseIterable { case characters, files, items, favorites, newItems, days, hours, minutes }
    static func pluralCategory(_ count: Int, language: String) -> String {
        if language == "ar" {
            if count == 0 { return "zero" }
            if count == 1 { return "one" }
            if count == 2 { return "two" }
            if (3...10).contains(count % 100) { return "few" }
            if (11...99).contains(count % 100) { return "many" }
            return "other"
        }
        return language == "en" && count == 1 ? "one" : "other"
    }
    static func count(_ value: Int, _ unit: CountUnit, language: String = language) -> String {
        string("count.\(unit.rawValue).\(pluralCategory(value, language: language))", language: language)
            .replacingOccurrences(of: "{count}", with: number(value, language: language))
    }
    static func relativeTime(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return string("现在") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
    static func selectionOffset(forPhysicalOffset offset: Int) -> Int { isRTL ? -offset : offset }
}

/// Interpolation keeps the resource key constant and never treats user content as a format string.
struct LocalizedMessage: ExpressibleByStringLiteral, ExpressibleByStringInterpolation {
    var key: String
    var arguments: [String]
    init(stringLiteral value: String) { key = value; arguments = [] }
    init(stringInterpolation: StringInterpolation) { key = stringInterpolation.key; arguments = stringInterpolation.arguments }
    struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) { arguments.reserveCapacity(interpolationCount) }
        mutating func appendLiteral(_ literal: String) { key += literal }
        mutating func appendInterpolation(_ value: Int) { append(L10n.number(value)) }
        mutating func appendInterpolation<T>(_ value: T) { append(String(describing: value)) }
        private mutating func append(_ value: String) { key += "%@"; arguments.append(value) }
    }
}
func L(_ message: LocalizedMessage) -> String {
    let template = L10n.string(message.key)
    guard !message.arguments.isEmpty else { return template }
    let parts = template.components(separatedBy: "%@")
    guard parts.count == message.arguments.count + 1 else { return template }
    return message.arguments.enumerated().reduce(parts[0]) { result, item in
        let argument = L10n.isRTL ? "\u{2068}" + item.element + "\u{2069}" : item.element
        return result + argument + parts[item.offset + 1]
    }
}
