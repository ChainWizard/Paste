// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PasteCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PasteCore", path: "Paste",
                exclude: ["App", "Views", "Resources/Info.plist", "Resources/Paste-iCloud.entitlements", "Resources/AppIcon.icns", "Models/AppState.swift"],
                sources: ["Models/ClipboardEntry.swift", "Services/HistoryRepository.swift", "Services/ImageProcessor.swift", "Services/ClipboardMonitor.swift", "Services/ClipboardWriter.swift", "Services/HistorySearch.swift", "Services/ContentAnalysis.swift", "Services/CommandDetector.swift", "Services/Localization.swift", "Services/SyncModel.swift", "Services/SyncCoordinator.swift", "Services/CloudKitTransport.swift", "Services/GlobalHotKey.swift", "Services/PasteCoordinator.swift", "Services/LoginItemController.swift", "Models/StorageSettings.swift", "Models/ExcludedApplication.swift"], resources: [.process("Resources/Localization")]),
        .testTarget(name: "PasteCoreTests", dependencies: ["PasteCore"], path: "PasteTests", resources: [.copy("Fixtures")])
    ]
)
