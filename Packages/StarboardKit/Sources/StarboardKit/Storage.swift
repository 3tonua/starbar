import Foundation

public protocol SnapshotStorage: Sendable {
    func load() async throws -> StoredState
    func save(_ state: StoredState) async throws
    func clear() async throws
}

public actor MemoryStorage: SnapshotStorage {
    private var state: StoredState

    public init(state: StoredState = StoredState()) {
        self.state = state
    }

    public func load() async throws -> StoredState { state }

    public func save(_ state: StoredState) async throws {
        self.state = state
    }

    public func clear() async throws {
        state = StoredState()
    }
}

/// JSON file storage. Demo and live profiles must use different directories.
public actor FileStorage: SnapshotStorage {
    private let url: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directory: URL, fileName: String = "snapshot.json") {
        self.url = directory.appendingPathComponent(fileName)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() async throws -> StoredState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return StoredState()
        }
        let data = try Data(contentsOf: url)
        return try decoder.decode(StoredState.self, from: data)
    }

    public func save(_ state: StoredState) async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder.encode(state)
        try data.write(to: url, options: .atomic)
    }

    public func clear() async throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
