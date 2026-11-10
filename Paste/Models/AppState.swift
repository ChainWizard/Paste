import AppKit
import Combine

@MainActor
final class AppState: ObservableObject {
    @Published var isPaused = false
    @Published var query = ""
    @Published var favoritesOnly = false
    @Published var contentFilter = "全部"
    @Published var appearance: String {
        didSet {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }

    init() {
        appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"
    }

    func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}
