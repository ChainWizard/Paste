import Foundation

struct ExcludedApplication: Identifiable, Codable, Equatable, Sendable {
    let bundleID: String
    let name: String
    var id: String { bundleID }

    static func read(at url: URL) throws -> ExcludedApplication {
        guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
              let identifier = bundle.bundleIdentifier, !identifier.isEmpty else { throw ExclusionFailure.invalidApplication }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
            bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? url.deletingPathExtension().lastPathComponent
        return ExcludedApplication(bundleID: identifier, name: name)
    }
    static func normalized(_ input: [ExcludedApplication]) -> [ExcludedApplication] {
        var unique: [String: ExcludedApplication] = [:]
        for app in input where !app.bundleID.isEmpty { unique[app.bundleID] = app }
        return unique.values.sorted { $0.name == $1.name ? $0.bundleID < $1.bundleID : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum ExclusionFailure: Error, LocalizedError {
    case invalidApplication
    var errorDescription: String? { L("请选择具有有效应用标识的 .app 应用。") }
}
