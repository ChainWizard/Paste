// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PasteCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PasteCore", path: "Paste",
                exclude: ["App", "Views", "Resources", "Models/AppState.swift"],
                sources: ["Models/ClipboardEntry.swift", "Services/HistoryRepository.swift", "Services/ImageProcessor.swift", "Services/ClipboardMonitor.swift", "Services/ClipboardWriter.swift", "Services/HistorySearch.swift", "Services/GlobalHotKey.swift", "Services/PasteCoordinator.swift", "Services/LoginItemController.swift", "Models/StorageSettings.swift", "Models/ExcludedApplication.swift"]),
        .testTarget(name: "PasteCoreTests", dependencies: ["PasteCore"], path: "PasteTests", resources: [.copy("Fixtures")])
    ]
)
