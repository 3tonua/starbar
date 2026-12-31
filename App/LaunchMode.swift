import Foundation

enum LaunchMode: Equatable {
    case demo
    case live

    static func resolve(arguments: [String] = CommandLine.arguments, defaults: UserDefaults = .standard) -> LaunchMode {
        if arguments.contains("--demo") {
            return .demo
        }
        if defaults.bool(forKey: "useDemoMode") {
            return .demo
        }
        return .live
    }

    var isDemo: Bool { self == .demo }

    var defaultsSuiteName: String? {
        isDemo ? "com.3tonua.starbar.demo" : nil
    }

    var storageDirectory: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = isDemo ? "Starbar-Demo" : "Starbar"
        return root.appendingPathComponent(folder, isDirectory: true)
    }
}
